[Home](../../README.md)

# Testing

Tests of the foundation packages live with them; see the foundation's [testing instructions](https://github.com/murilosdv/aur.foundation/blob/main/docs/instructions/testing.md). This page covers this service.

## What we test

Our own logic, never the framework or a package: a test that would pass with our code deleted is not worth keeping.

- Explicit `// Arrange`, `// Act`, `// Assert` sections (`// Arrange & Act` when they merge) and a `DisplayName` that reads as a rule.
- Scenario sets use `TheoryData` with `MemberData`, not long `InlineData` lists.
- A helper used only inside one test file stays in it; a fixture or stub several tests use is its own file ([conventions](./conventions.md)).
- Test folders mirror the source folders. `--filter-trait "Feature=Idempotency"` runs one feature.

| Project | Holds |
|---|---|
| `tests/Tests` | **Unit tests, no services:** the real settings files (they bind strictly and are valid) and our input rules (request validators, the caller). |
| `tests/Tests.Integration` | **Everything that needs a service:** the features on a real PostgreSQL (`Features/`), and the application through `WebApplicationFactory` with real Keycloak tokens (`App.Api/`: the blog over HTTP, its OpenAPI document, API keys, Keycloak tokens). `Support/` holds the fixtures and `TestDatabase`. |

## Services

These tests use the real PostgreSQL and Keycloak because a fake only proves the fake works (SQL translation, the claims Keycloak really writes, how roles and scopes reach the application), from the devsbx:
the infrastructure shared by every project of the machine (`aur.devsbx/docker-compose.yaml`). `make test` starts it first (nothing happens when it is already up); `dotnet test` on its own needs it running: `make sbx-up` starts it, `make sbx-down` stops its containers. It runs on its own, so nothing of it belongs to this repository. Without it the tests fail with a message saying what to start; they never skip, since a silent skip hides regressions.

- **PostgreSQL** on `127.0.0.1:5432`, `postgres` / `postgres`. Each test class creates a database `archetypes_<guid>` from the model and drops it afterwards.
- **Keycloak** at `http://127.0.0.1:8080`, realm `aurorelabs`, audience `api`, scopes `api.read` and `api.write`. Machine callers (client credentials, secret `local-dev-secret`): `caller-alice`, `caller-bob`, `caller-carol`, `caller-dave`, called alice, bob, carol and dave in the tests.
  alice, carol and dave are readers; bob is an admin and editor; carol never gets an author profile.

Use `127.0.0.1`, not `localhost`: Docker in WSL does not forward IPv6 and `localhost` resolves to `::1` first, so a connection can hang about twenty seconds. The Keycloak tests use an IPv4-only handler (`Ipv4Handler`) for this; do the same in any client test.
Email is never sent by the tests: `RecordingEmailSender` takes the place of the mail server, so a test reads what would have been sent and can make the server go down. Mailpit is only for running the service yourself.
WSL stops idle distributions after a few seconds, taking Docker with it; keep a WSL session open while the tests run.

## Running

```
dotnet test --solution Archetypes.Api.slnx
dotnet test --project tests/Tests/Tests.csproj                           # unit only, no services
dotnet test --project tests/Tests.Integration/Tests.Integration.csproj   # needs the devsbx
make test                                                                # starts the devsbx, everything with coverage and the report
make wsl-test                                                            # the same, in WSL
```

`make test` runs every test project with coverage, then the coverage report (`artifacts/coverage-report/index.html`, with its summary printed). `make` also has `test-unit`, `report` (opens the coverage report), `clean`, `sbx-up` / `sbx-down` for the devsbx and `sonar` (starts the devsbx with SonarQube, begin, build, tests with coverage, end, and leaves SonarQube running so the result can be read (`make sonar-down` in the devsbx removes it); the token is `SONAR_TOKEN` in `.env`). Results go to `artifacts/test-results`.
`make wsl-test` does the same in WSL, for when Windows blocks the test binaries (Smart App Control), from Windows or from a WSL shell: it copies the repository to `~/.cache/aur/<repo>` in the Linux file system (no `bin` and `obj` shared with Windows, and faster than `/mnt/d`), runs the tests there and brings back `artifacts/` (so `make report` works as usual) and the files the run changed. WSL needs the .NET SDK of `global.json`, `make` and `rsync`. `make wsl-test-unit` is `make test-unit` in WSL.
The .NET tools (ReportGenerator, the SonarQube scanner and the EF tools) are local tools in `.config/dotnet-tools.json`, at fixed versions: `make test`, `make sonar` and the migration and database targets restore them first, `make tools` does only that, and `make tools-update` moves every one to its latest version (commit the manifest it rewrites).

## What is left out of coverage

The number is about the code that matters, so three things are not counted, in the coverage report (`REPORT_CLASS_FILTERS`) and in SonarQube (`SONAR_COVERAGE_EXCLUSIONS`), both in the `Makefile`:

- **The Playground** (`src/App.Api/Playground`): examples of platform features that you delete when you do not need them, so their tests are the ones you write when you keep one.
- **`Program.cs`:** the host start and its two crash handlers; the application tests start the real host.
- **Constants** (`AppPatterns`, `AppErrors`): `[ExcludeFromCodeCoverage]`, as in the foundation.

The code the compiler generates (the OpenAPI interceptors in `Microsoft.AspNetCore.OpenApi.Generated` and `System.Runtime.CompilerServices`, and `[GeneratedRegex]` in `System.Text.RegularExpressions.Generated`) is not ours either: the coverage report leaves it out, and SonarQube never sees it, since it analyses the source files.

The generated migrations (`tools/Tools.Migrations/History`) are out of the analysis altogether. What needs a real server and has no test here (the SMTP sender) stays in the number on purpose.

## Pull requests

`main` takes changes only through a squashed pull request that is up to date with it and has passed `Conventional commit`, `Format` and `Test`; nobody can bypass it (the ruleset "Protect main" in the repository settings). [`pr-check.yaml`](../../.github/workflows/pr-check.yaml) checks the formatting and runs every test against the devsbx of `aur.devsbx` (PostgreSQL and Keycloak), checked out next to the code. [`conventional-commits.yaml`](../../.github/workflows/conventional-commits.yaml) checks the title and the commits with the foundation's shared action, in a workflow of its own so that editing the title re-runs only that check (an edit would otherwise re-run the others as skipped, and a skipped required check counts as passed). Nothing runs again after the merge: an up-to-date branch means what is merged is what was tested.
