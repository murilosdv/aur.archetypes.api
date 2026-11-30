# syntax=docker/dockerfile:1

ARG SOLUTION=Archetypes.Api.slnx

## Restore: packages, in a layer that only changes with the project files ##
FROM mcr.microsoft.com/dotnet/sdk:11.0 AS restore
ARG SOLUTION
WORKDIR /src

COPY global.json Directory.Build.props Directory.Packages.props $SOLUTION ./
COPY --parents src/*/*.csproj tests/*/*.csproj tools/*/*.csproj ./
RUN dotnet restore "$SOLUTION"

## Build: the sources ##
FROM restore AS build
COPY . .

## Publish: the application ##
FROM build AS publish
RUN dotnet publish src/App.Api/App.Api.csproj --configuration Release --no-restore --output /app

## Runtime: the application on the ASP.NET image, not as root ##
FROM mcr.microsoft.com/dotnet/aspnet:11.0 AS runtime
WORKDIR /app
COPY --from=publish /app .

EXPOSE 8080
USER app

ENTRYPOINT ["dotnet", "Archetypes.Api.dll"]
