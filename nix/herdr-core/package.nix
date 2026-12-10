# herdr-core, the declared core: upstream's own static release binary, pinned by its release's manifest.
#
# manifest.json is https://releases.herdr.dev/core/<version>/manifest.json, kept verbatim, so that a bump replaces the
# file whole and diffs cleanly against upstream's. The derivation reads it for the version and, for the system it is
# built for, the archive's URL and SHA-256 (hex, as fetchurl takes it). The manifest must never be older than the
# core a machine runs: saved state only moves forward, and an older core must not start on state a newer one wrote.
{
  lib,
  stdenvNoCC,
  fetchurl,
}:
let
  manifest = lib.importJSON ./manifest.json;
  # The Linux targets of a release, by Nix system.
  targets = {
    x86_64-linux = "linux-x86_64";
    aarch64-linux = "linux-aarch64";
  };
  inherit (stdenvNoCC.hostPlatform) system;
  target =
    manifest.targets.${targets.${system} or (throw "herdr-core: no release target for ${system}")};
in
stdenvNoCC.mkDerivation {
  pname = "herdr-core";
  inherit (manifest) version;
  src = fetchurl {
    inherit (target) url sha256;
  };
  sourceRoot = ".";
  dontConfigure = true;
  dontBuild = true;
  # A static musl build: nothing to patch, and its bytes (and GNU build id) stay as released.
  dontStrip = true;
  dontPatchELF = true;
  installPhase = ''
    runHook preInstall
    install -Dm755 herdr-core $out/bin/herdr-core
    ln -s herdr-core $out/bin/hc
    install -Dm644 LICENSE THIRD-PARTY-NOTICES -t $out/share/licenses/herdr-core
    runHook postInstall
  '';
  passthru = { inherit manifest; };
  meta = {
    description = "Persistent terminal and coding agent backend for Herdr (release binary)";
    homepage = "https://github.com/herdrdev/herdr-core";
    license = lib.licenses.asl20;
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    platforms = lib.attrNames targets;
    mainProgram = "hc";
  };
}
