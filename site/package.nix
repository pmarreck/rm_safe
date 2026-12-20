{ pkgs, elmPkgs, self }:
let
  app = import ./default.nix { pkgs = elmPkgs; };
  lua = pkgs.fetchurl {
    url = "https://registry.npmjs.org/fengari-web/-/fengari-web-0.1.4.tgz";
    hash = "sha256-rZ3DA4rPLiyg0lzuvLFgeupOIYkre/K1Kc9UQm8gX9s=";
  };
  ghostty = pkgs.fetchurl {
    url = "https://registry.npmjs.org/ghostty-web/-/ghostty-web-0.4.0.tgz";
    hash = "sha256-kL9HO2x/Q6teUu6Y2CleBPscawe5KOl5VInfHoy4gC4=";
  };
in pkgs.runCommand "rm-safe-pages" {
  nativeBuildInputs = [ pkgs.nodejs pkgs.librsvg pkgs.luajit ];
  FONTCONFIG_FILE = pkgs.makeFontsConf { fontDirectories = [ pkgs.dejavu_fonts ]; };
  revision = self.rev or "";
  count = if self ? revCount then toString self.revCount else "";
} ''
  mkdir "$out"
  export XDG_CACHE_HOME="$TMPDIR/cache"
  cp -r ${./.} site
  mkdir bin lua
  cp ${../bin/rm-safe} bin/rm-safe
  cp ${app}/elm.min.js elm.js
  tar -xzf ${lua} -C lua package/dist/fengari-web.js package/LICENSE
  cp ${../README.md} README.md
  cp ${../LICENSE} LICENSE
  tar -xzf ${ghostty} package/dist/ghostty-web.umd.cjs package/LICENSE
  # Capture native help using only synthetic account paths.
  export HOME=/demo XDG_DATA_HOME=/demo
  luajit ${../bin/rm-safe} --help > help.txt
  luajit ${../bin/rm-safe} --about > about.txt
  node site/generate.mjs "$out" package "$revision" "$count"
  cp site/icon.svg "$out/"
  rsvg-convert -w 32 site/icon.svg -o "$out/icon.png"
  rsvg-convert -w 180 site/icon.svg -o "$out/touch.png"
  rsvg-convert preview.svg -o "$out/preview.png"
  node site/test.mjs "$out"
''
