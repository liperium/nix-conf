{ pkgs, ... }:
let
  # Static site: PDFs are processed in the browser, there is no backend.
  # Not services.bentopdf: it writes its own Caddy vhost, which would bypass
  # shuttle.sites (Keycloak login, Cloudflare check, monitor, Homer tile).
  # Rules follow upstream's nginx.conf.
  staticSite = ''
    root * ${pkgs.bentopdf}
    encode gzip
    try_files {path} {path}.html {path}/index.html

    # Cross-origin isolation: LibreOffice WASM (Office files) needs SharedArrayBuffer.
    header {
      Cross-Origin-Opener-Policy same-origin
      Cross-Origin-Embedder-Policy require-corp
      Cross-Origin-Resource-Policy cross-origin
    }

    # Shipped only as .gz; the browser has to decompress them itself.
    @lowasm path /libreoffice-wasm/soffice.wasm.gz
    header @lowasm {
      Content-Type application/wasm
      Content-Encoding gzip
    }
    @lodata path /libreoffice-wasm/soffice.data.gz
    header @lodata {
      Content-Type application/octet-stream
      Content-Encoding gzip
    }

    file_server
  '';
in
{
  shuttle.sites = {
    bentopdf = {
      host = "pdf.mattysgervais.com";
      exposure = "public";
      ssoGroups = [
        "admins"
        "family"
        "friends"
      ];
      extraConfig = staticSite;
      homer = {
        enable = true;
        group = "Cloud & Tools";
        order = 50;
        subtitle = "PDF utilities";
        icon = "bentopdf";
      };
      monitor.name = "PDF Tools";
    };
    bentopdf-internal = {
      host = "pdf.mur.mattysgervais.com";
      exposure = "internal";
      extraConfig = staticSite;
      monitor.enable = false; # same app as pdf.mattysgervais.com
    };
  };
}
