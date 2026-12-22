# The static site, built from the site repo's committed package-lock.json.
# importNpmLock reads the lockfile directly, so there is no npmDepsHash to bump
# when the site's dependencies change.
{
  lib,
  buildNpmPackage,
  importNpmLock,
  nodejs_24,
  src,
}:
buildNpmPackage {
  pname = "redwoodsociety.org";
  inherit ((lib.importJSON "${src}/package.json")) version;
  inherit src;

  # The site pins Node 24 in .nvmrc.
  nodejs = nodejs_24;
  npmDeps = importNpmLock { npmRoot = src; };
  inherit (importNpmLock) npmConfigHook;

  # Ship build/web only. build/web-ssr is an intermediate prerender bundle.
  # CNAME and 404.html exist for GitHub Pages; Caddy sends a real 404.
  installPhase = ''
    runHook preInstall
    cp -r build/web $out
    rm -f $out/CNAME $out/404.html
    runHook postInstall
  '';
}
