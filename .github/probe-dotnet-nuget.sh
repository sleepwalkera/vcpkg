#!/bin/bash
set -euo pipefail

owner="${GITHUB_REPOSITORY_OWNER:?GITHUB_REPOSITORY_OWNER is required}"
feed="https://nuget.pkg.github.com/${owner}/index.json"
os_name="$(printf '%s' "${RUNNER_OS:-linux}" | tr '[:upper:]' '[:lower:]')"
arch_name="$(printf '%s' "${RUNNER_ARCH:-x64}" | tr '[:upper:]' '[:lower:]')"
pkg_id="vcpkg-dotnet-probe-${GITHUB_RUN_ID}-${os_name}-${arch_name}"
version="1.0.${GITHUB_RUN_NUMBER}"
tmp="$(mktemp -d)"
config="${tmp}/NuGet.Config"
nuspec="${tmp}/probe.nuspec"

cleanup() {
    rm -rf "$tmp"
}
trap cleanup EXIT

mkdir -p "${tmp}/payload/share"
printf 'dotnet-nuget-probe\n' > "${tmp}/payload/share/probe.txt"

python3 - "$config" "$owner" <<'PY'
import os, sys
from xml.sax.saxutils import escape
path, owner = sys.argv[1], sys.argv[2]
token = escape(os.environ['GITHUB_TOKEN'], {'"': '&quot;'})
text = f'''<?xml version="1.0" encoding="utf-8"?>
<configuration>
  <packageSources>
    <clear />
    <add key="nuget.org" value="https://api.nuget.org/v3/index.json" />
    <add key="github" value="https://nuget.pkg.github.com/{owner}/index.json" />
  </packageSources>
  <packageSourceCredentials>
    <github>
      <add key="Username" value="{owner}" />
      <add key="ClearTextPassword" value="{token}" />
    </github>
  </packageSourceCredentials>
</configuration>
'''
open(path, 'w').write(text)
os.chmod(path, 0o600)
PY

cat > "$nuspec" <<EOF
<?xml version="1.0" encoding="utf-8"?>
<package>
  <metadata>
    <id>${pkg_id}</id>
    <version>${version}</version>
    <authors>vcpkg</authors>
    <description>vcpkg dotnet NuGet probe</description>
    <packageTypes>
      <packageType name="vcpkg" />
    </packageTypes>
  </metadata>
  <files>
    <file src="${tmp}/payload/**" target="" />
  </files>
</package>
EOF

echo "== dotnet environment =="
dotnet --info
dotnet --list-sdks
dotnet package download --help > "${tmp}/help-package-download.txt"
sed -n '1,40p' "${tmp}/help-package-download.txt"
dotnet nuget push --help > "${tmp}/help-nuget-push.txt"
sed -n '1,40p' "${tmp}/help-nuget-push.txt"
dotnet pack --help > "${tmp}/help-pack.txt"
sed -n '1,40p' "${tmp}/help-pack.txt"

echo "== dotnet package download from nuget.org =="
dotnet package download Newtonsoft.Json@13.0.3 \
    --output "${tmp}/nugetorg" \
    --source https://api.nuget.org/v3/index.json
find "${tmp}/nugetorg" -maxdepth 4 -type f | sort

echo "== dotnet pack from vcpkg-style nuspec =="
mkdir -p "${tmp}/project" "${tmp}/dotnet-pack"
cat > "${tmp}/project/project.csproj" <<'EOF'
<Project Sdk="Microsoft.NET.Sdk">
  <PropertyGroup>
    <TargetFramework>net10.0</TargetFramework>
    <IsPackable>true</IsPackable>
    <IncludeBuildOutput>false</IncludeBuildOutput>
  </PropertyGroup>
</Project>
EOF
printf 'public sealed class Probe {}\n' > "${tmp}/project/Probe.cs"
dotnet pack "${tmp}/project/project.csproj" \
    -c Release \
    -p:NuspecFile="$nuspec" \
    -p:NuspecBasePath="$tmp" \
    -p:PackageOutputPath="${tmp}/dotnet-pack" \
    --nologo
nupkg="$(find "${tmp}/dotnet-pack" -maxdepth 1 -name '*.nupkg' -print -quit)"
test -n "$nupkg"
python3 - "$nupkg" <<'PY'
import sys, zipfile
z = zipfile.ZipFile(sys.argv[1])
names = z.namelist()
print('nupkg entries:')
for name in names:
    print(' ', name)
assert 'share/probe.txt' in names, 'payload file is missing from nupkg'
PY

echo "== dotnet nuget push =="
dotnet nuget push "$nupkg" \
    --source "$feed" \
    --configfile "$config" \
    --skip-duplicate \
    --no-symbols

echo "== dotnet package download from GitHub Packages =="
dotnet package download "${pkg_id}@${version}" \
    --output "${tmp}/github-download" \
    --source "$feed" \
    --configfile "$config"
find "${tmp}/github-download" -maxdepth 4 -type f | sort

if [ "${INTEROP:-0}" = "1" ]; then
    echo "== Mono interop =="
    sudo apt-get update
    sudo apt-get install -y mono-complete
    nuget_exe="${tmp}/nuget.exe"
    curl -fsSL -o "$nuget_exe" https://dist.nuget.org/win-x86-commandline/v8.0.0/nuget.exe
    mono "$nuget_exe" help -ForceEnglishOutput > "${tmp}/nuget-help.txt"
    sed -n '1,5p' "${tmp}/nuget-help.txt"

    echo "== Mono installs dotnet-created nupkg =="
    packages_config="${tmp}/packages.config"
    cat > "$packages_config" <<EOF
<?xml version="1.0" encoding="utf-8"?>
<packages>
  <package id="${pkg_id}" version="${version}" />
</packages>
EOF
    mono "$nuget_exe" install "$packages_config" \
        -Source "$feed" \
        -ConfigFile "$config" \
        -OutputDirectory "${tmp}/mono-install" \
        -ExcludeVersion \
        -PreRelease \
        -PackageSaveMode nupkg \
        -DirectDownload \
        -NoHttpCache \
        -NonInteractive
    test -f "${tmp}/mono-install/${pkg_id}/${pkg_id}.nupkg"

    echo "== Mono creates, pushes, then dotnet downloads =="
    mono_id="${pkg_id}-mono"
    mono_nuspec="${tmp}/probe-mono.nuspec"
    sed "s/${pkg_id}/${mono_id}/g" "$nuspec" > "$mono_nuspec"
    mkdir -p "${tmp}/mono-pack"
    mono "$nuget_exe" pack "$mono_nuspec" \
        -OutputDirectory "${tmp}/mono-pack" \
        -NoDefaultExcludes \
        -NonInteractive
    mono_nupkg="$(find "${tmp}/mono-pack" -maxdepth 1 -name '*.nupkg' -print -quit)"
    test -n "$mono_nupkg"
    mono "$nuget_exe" push "$mono_nupkg" \
        -Source "$feed" \
        -ApiKey "$GITHUB_TOKEN" \
        -SkipDuplicate \
        -NonInteractive
    dotnet package download "${mono_id}@${version}" \
        --output "${tmp}/dotnet-mono-download" \
        --source "$feed" \
        --configfile "$config"
    find "${tmp}/dotnet-mono-download" -maxdepth 4 -type f | sort
fi

echo "probe completed"
