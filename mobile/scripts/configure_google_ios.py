"""Configure public Google iOS credentials; no client secret is needed."""
import argparse
import plistlib
import re
from pathlib import Path


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("client_id", help="OAuth client ID of type iOS")
    args = parser.parse_args()
    if not re.fullmatch(r"[A-Za-z0-9-]+\.apps\.googleusercontent\.com", args.client_id):
        parser.error("Expected a public *.apps.googleusercontent.com client ID")
    root = Path(__file__).resolve().parents[1]
    scheme = ".".join(reversed(args.client_id.split(".")))
    for platform in ("ios", "macos"):
        path = root / platform / "Runner" / "Info.plist"
        with path.open("rb") as handle:
            data = plistlib.load(handle)
        # Preserve unrelated URL handlers and replace only our Google handler.
        handlers = [h for h in data.get("CFBundleURLTypes", [])
                    if h.get("CFBundleURLName") != "google-sign-in"]
        handlers.append({"CFBundleURLName": "google-sign-in",
                         "CFBundleURLSchemes": [scheme]})
        data["CFBundleURLTypes"] = handlers
        data["GIDClientID"] = args.client_id
        with path.open("wb") as handle:
            plistlib.dump(data, handle, sort_keys=False)
    (root / "lib" / "config" / "google_client_config.dart").write_text(
        "// Public OAuth iOS client ID, configured by scripts/configure_google_ios.py.\n"
        f"const compiledGoogleIosClientId = '{args.client_id}';\n", encoding="utf-8")
    print("Updated iOS/macOS URL schemes and public Flutter client ID.")


if __name__ == "__main__":
    main()
