# khronos-go, the Mapgears timesheet tray app.
#
# The default build shows the UI in its own window: a child process that
# dlopens WebKitGTK 4.1 (no cgo). NixOS has no /usr/lib, so the library
# directories are baked in through window.LibDirs instead of LD_LIBRARY_PATH,
# which would leak into rsync, ssh and the browser. liteBuild = true builds the
# browser-only flavour.
{
  lib,
  buildGoModule,
  webkitgtk_4_1,
  gtk3,
  glib,
  src,
  liteBuild ? false,
}:

buildGoModule {
  pname = "khronos" + lib.optionalString liteBuild "-lite";
  version = "0.9-dev";
  inherit src;
  vendorHash = "sha256-RGteD/wyMqYrCqtY750thE+T7KfjudYc1EjTtIc1f1w=";
  subPackages = [ "cmd/khronos" ];
  env.CGO_ENABLED = "0";
  tags = lib.optional liteBuild "lite";
  ldflags = [
    "-s"
    "-w"
  ]
  ++
    lib.optional (!liteBuild)
      "-X mapgears.com/khronos/internal/window.LibDirs=${
        lib.makeLibraryPath [
          webkitgtk_4_1
          gtk3
          glib
        ]
      }";
  meta.mainProgram = "khronos";
}
