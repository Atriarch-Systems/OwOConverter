# Use Microsoft's official build .NET image.
# https://hub.docker.com/_/microsoft-dotnet-sdk/
FROM mcr.microsoft.com/dotnet/sdk:10.0 AS build
WORKDIR /app

# Build arguments for private NuGet feed
ARG NUGET_FEED_URL
ARG NUGET_USER
ARG NUGET_PASS

# Configure NuGet for private feed if provided
RUN if [ ! -z "$NUGET_FEED_URL" ] && [ ! -z "$NUGET_USER" ] && [ ! -z "$NUGET_PASS" ]; then \
        echo '<?xml version="1.0" encoding="utf-8"?>' > nuget.config && \
        echo '<configuration>' >> nuget.config && \
        echo '  <packageSources>' >> nuget.config && \
        echo '    <clear />' >> nuget.config && \
        echo "    <add key=\"PrivateFeed\" value=\"$NUGET_FEED_URL\" />" >> nuget.config && \
        echo '  </packageSources>' >> nuget.config && \
        echo '  <packageSourceCredentials>' >> nuget.config && \
        echo '    <PrivateFeed>' >> nuget.config && \
        echo "      <add key=\"Username\" value=\"$NUGET_USER\" />" >> nuget.config && \
        echo "      <add key=\"ClearTextPassword\" value=\"$NUGET_PASS\" />" >> nuget.config && \
        echo '    </PrivateFeed>' >> nuget.config && \
        echo '  </packageSourceCredentials>' >> nuget.config && \
        echo '</configuration>' >> nuget.config; \
    fi

# Copy project files and restore dependencies
COPY src/*.csproj ./src/
COPY UwUConverter.Test/*.csproj ./UwUConverter.Test/
RUN dotnet restore "./src/UwUConverter.csproj"
RUN dotnet restore "./UwUConverter.Test/UwUConverter.Tests.csproj"

# Copy source code (maintain directory structure)
COPY src/ ./src/
COPY UwUConverter.Test/ ./UwUConverter.Test/

# Build a release artifact from the src directory
RUN dotnet publish "./src/UwUConverter.csproj" -c Release -o out

# Microsoft's chiseled runtime image: no shell and no package manager.
# https://github.com/dotnet/dotnet-docker/blob/main/documentation/ubuntu-chiseled.md
FROM mcr.microsoft.com/dotnet/aspnet:10.0-noble-chiseled-extra AS base
WORKDIR /app

# CVE-2026-84782: upgrade libssl3 and openssl to the current bookworm
# security build (>= 3.0.22-1~deb12u2). Targeted, unpinned install so the
# layer tracks the distro's current release instead of rotting; the dpkg
# check fails the build if the mirror does not supply the required floor.
RUN apt-get update \
    && apt-get install -y --no-install-recommends --only-upgrade libssl3 openssl \
    && rm -rf /var/lib/apt/lists/* \
    && for pkg in libssl3 openssl; do \
         installed=$(dpkg-query -W -f='${Version}' "$pkg") \
         && dpkg --compare-versions "$installed" ge "3.0.22-1~deb12u2" \
         || { echo "FATAL: $pkg is $installed, need >= 3.0.22-1~deb12u2" >&2; exit 1; }; \
       done

COPY --from=build /app/out ./
# The image's built-in non-root user, by number so Kubernetes can check it.
USER 1654
EXPOSE 8080
ENV ASPNETCORE_HTTP_PORTS=8080

# Run the web service on container startup.
ENTRYPOINT ["dotnet", "UwUConverter.dll"]
