# syntax=docker/dockerfile:1

ARG PROJECT=src/App.Api/App.Api.csproj

## Restore: the packages of the application only, in a layer that only changes with its project files ##
FROM mcr.microsoft.com/dotnet/sdk:11.0 AS restore
ARG PROJECT
WORKDIR /src

COPY global.json Directory.Build.props Directory.Packages.props ./
COPY --parents src/*/*.csproj ./
RUN dotnet restore "$PROJECT"

## Publish: the sources, then the application ##
FROM restore AS publish
ARG PROJECT
COPY . .
RUN dotnet publish "$PROJECT" --configuration Release --no-restore --output /app

## Runtime: the application on the ASP.NET image, not as root ##
FROM mcr.microsoft.com/dotnet/aspnet:11.0 AS runtime
WORKDIR /app
COPY --from=publish /app .

EXPOSE 8080
USER app

ENTRYPOINT ["dotnet", "Archetypes.Api.dll"]
