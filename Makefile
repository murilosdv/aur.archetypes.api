-include .env

# Git Bash would turn the /k: and /d: arguments of the scanner into paths
export MSYS2_ARG_CONV_EXCL := *

# Project
SOLUTION := Archetypes.Api.slnx
ARTIFACTS := artifacts
TEST_RESULTS := $(ARTIFACTS)/test-results
COVERAGE_DIR := $(ARTIFACTS)/coverage-report
COVERAGE_REPORT := $(COVERAGE_DIR)/index.html

# Coverage report (ReportGenerator, a local tool: .config/dotnet-tools.json); the same exclusions as SonarQube, plus the migrations tool
# and the code the compiler generates (the OpenAPI interceptors, GeneratedRegex), which SonarQube never sees
# No merged coverage file (--no-artifact-post-processing): the merge would leave an empty TestResults folder in the root
COBERTURA_COVERAGE := --coverage --coverage-output-format cobertura --no-artifact-post-processing
REPORT_ASSEMBLY_FILTERS := +Archetypes.Api;+Aurore.Archetypes.*;-Aurore.Archetypes.Api.Tools.Migrations
REPORT_CLASS_FILTERS := -Aurore.Archetypes.Api.App.Api.Playground.*;-Program;-Microsoft.AspNetCore.OpenApi.Generated*;-System.Runtime.CompilerServices*;-System.Text.RegularExpressions.Generated*
REPORTGENERATOR := dotnet tool run reportgenerator "-reports:$(TEST_RESULTS)/*.cobertura.xml" "-targetdir:$(COVERAGE_DIR)" "-reporttypes:Html;TextSummary" "-assemblyfilters:$(REPORT_ASSEMBLY_FILTERS)" "-classfilters:$(REPORT_CLASS_FILTERS)"

# devsbx
SBX_DIR ?= ../aur.devsbx
SBX := $(MAKE) -C $(SBX_DIR)

# WSL: a target run in Linux, where Smart App Control does not block the test binaries; from Windows through wsl, from WSL directly.
# It runs on a copy in the Linux file system (~/.cache/aur/<repo>: no bin and obj shared with Windows, and faster than /mnt/d).
# Afterwards artifacts/ comes back, and so do the files the target changed (dotnet format, a new migration); a file edited here
# during the run is newer and stays (rsync --update). A file the target deletes is not deleted here.
WSL_DIR := ~/.cache/aur/$(notdir $(CURDIR))
WSL_SHELL := $(if $(filter Linux,$(shell uname -s)),bash -c,wsl --cd "$(CURDIR)" -e bash -lc)
WSL_SYNC := mkdir -p $(WSL_DIR) && rsync -a --delete --exclude bin/ --exclude obj/ --exclude $(ARTIFACTS)/ ./ $(WSL_DIR)/
WSL_BACK := rsync -a --update --exclude bin/ --exclude obj/ --exclude $(ARTIFACTS)/ --exclude .git/ $(WSL_DIR)/ ./
WSL_ARTIFACTS := rm -rf $(ARTIFACTS) && { [ ! -d $(WSL_DIR)/$(ARTIFACTS) ] || cp -r $(WSL_DIR)/$(ARTIFACTS) .; }
wsl = $(WSL_SHELL) '$(WSL_SYNC) && make -C $(WSL_DIR) $(1) SBX_DIR="$$(pwd)/$(SBX_DIR)"; status=$$?; $(WSL_BACK); $(WSL_ARTIFACTS); exit $$status'

# SonarQube (SONAR_TOKEN is a secret: .env)
SONAR_HOST ?= http://127.0.0.1:9000
SONAR_PROJECT_NAME ?= aur.archetypes.api
SONAR_COVERAGE := $(TEST_RESULTS)/*.xml
SONAR_COVERAGE_EXCLUSIONS := src/App.Api/Playground/**,src/App.Api/Program.cs
SONAR_EXCLUSIONS := tools/Tools.Migrations/History/**
SONAR_BEGIN := dotnet sonarscanner begin /k:"$(SONAR_PROJECT_NAME)" /d:sonar.host.url="$(SONAR_HOST)" /d:sonar.token="$(SONAR_TOKEN)" /d:sonar.cs.vscoveragexml.reportsPaths="$(SONAR_COVERAGE)" /d:sonar.exclusions="$(SONAR_EXCLUSIONS)" /d:sonar.coverage.exclusions="$(SONAR_COVERAGE_EXCLUSIONS)"
SONAR_END := dotnet sonarscanner end /d:sonar.token="$(SONAR_TOKEN)"
XML_COVERAGE := --coverage --coverage-output-format xml --no-artifact-post-processing

# Migrations and database
CONNECTION ?= Host=127.0.0.1;Database=archetypes-api;Username=postgres;Password=postgres
MIGRATIONS := tools/Tools.Migrations
HISTORY := History
INITIAL := InitialDb
NAME := $(word 2,$(MAKECMDGOALS))
EF := dotnet ef
EF_MIGRATIONS := $(EF) migrations
EF_DATABASE := $(EF) database
EF_ARGS := --project $(MIGRATIONS)
EF_CONNECTION := -- "$(CONNECTION)"

.PHONY: tools tools-update sbx-up sbx-down sonar test test-unit wsl-test wsl-test-unit report clean migration-add migration-remove migration-script migration-check db-update db-drop db-reset

## Tools: the .NET tools of .config/dotnet-tools.json; tools-update moves them all to their latest version (commit the manifest) ##

tools:
	dotnet tool restore

tools-update:
	dotnet tool update --all --local

## devsbx ##

sbx-up:
	$(SBX) docker-up

sbx-down:
	$(SBX) docker-down

## SonarQube: starts the devsbx with SonarQube and leaves it running; make sonar-down (devsbx) removes it ##

sonar: tools
	$(SBX) docker-up PROFILE=sonar
	rm -rf $(TEST_RESULTS)
	@$(SONAR_BEGIN)
	dotnet build $(SOLUTION) --no-incremental
	dotnet test --solution $(SOLUTION) $(XML_COVERAGE)
	@$(SONAR_END)

## Tests: make test starts the devsbx first (nothing happens when it is already up), runs everything with coverage, then the report ##

test: tools sbx-up
	rm -rf $(TEST_RESULTS) $(COVERAGE_DIR)
	dotnet test --solution $(SOLUTION) $(COBERTURA_COVERAGE)
	$(REPORTGENERATOR)
	cat $(COVERAGE_DIR)/Summary.txt

test-unit:
	dotnet test --project tests/Tests/Tests.csproj

report:
	cmd.exe /c start $(subst /,\,$(COVERAGE_REPORT))

## WSL: a target of this Makefile, run in WSL; wsl-<target> runs <target> ##

wsl-test:
	$(call wsl,test)

wsl-test-unit:
	$(call wsl,test-unit)

## Clean ##

clean:
	rm -rf $(ARTIFACTS)
	find . -path './.git' -prune -o -type d \( -name bin -o -name obj \) -prune -exec rm -rf {} +

## Migrations ##

migration-add: tools
	$(EF_MIGRATIONS) add "$(or $(NAME),$(INITIAL))" $(EF_ARGS) --output-dir $(HISTORY) $(EF_CONNECTION)

migration-remove: tools
	$(EF_MIGRATIONS) remove $(EF_ARGS) $(EF_CONNECTION)

migration-script: tools
	$(EF_MIGRATIONS) script $(EF_ARGS) $(EF_CONNECTION)

migration-check: tools
	$(EF_MIGRATIONS) has-pending-model-changes $(EF_ARGS) $(EF_CONNECTION)

## Database ##

db-update: tools
	$(EF_DATABASE) update $(EF_ARGS) $(EF_CONNECTION)

db-drop: tools
	$(EF_DATABASE) drop $(EF_ARGS) --force $(EF_CONNECTION)

# One migration, InitialDb, while the model is in development: drop, forget every migration, create it again and apply it
db-reset: tools
	-$(EF_DATABASE) drop $(EF_ARGS) --force $(EF_CONNECTION)
	-while $(EF_MIGRATIONS) remove $(EF_ARGS) $(EF_CONNECTION); do :; done
	$(EF_MIGRATIONS) add $(INITIAL) $(EF_ARGS) --output-dir $(HISTORY) $(EF_CONNECTION)
	$(EF_DATABASE) update $(EF_ARGS) $(EF_CONNECTION)

%:
	@:
