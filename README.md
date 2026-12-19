# Cyberia

Cyberia is a Millennium plugin that adds an **Enter Cyberia** action to Steam app pages. It checks configured API endpoints, downloads a ZIP package, validates it, and passes it to ACCELA for installation.

## Current architecture

Cyberia now uses the Starlight plugin engine:

- The millennium.toml file is the plugin manifest.
- The backend directory contains the Lua backend and RPC methods.
- The frontend directory contains the Millennium Quick Access settings page.
- The webview directory injects Cyberia controls into Steam Store and Community app pages.
- The original Trixie font is bundled as a plugin resource.

The legacy Python backend, plugin.json manifest, and manual Steam UI copy/injection flow have been removed.

## Requirements

- Millennium 3.4.0 or newer with the Starlight plugin engine.
- Bun 1.0 or newer to build the plugin.
- curl available on the system for streamed downloads.
- ACCELA installed to process and install downloaded packages.

## Build

Run these commands from the repository root:

1. Install dependencies with bun install.
2. Build and install the plugin with bun run build.
3. Enable Cyberia in Millennium Settings if it is not enabled automatically.

For development, run bun run dev. Starlight watches source files and restarts or reloads the plugin according to millennium.toml.

## Configuration

Open Cyberia from Millennium Quick Access or click **Settings** next to the Cyberia button on a Steam app page.

Each API entry has a name, URL template, optional bearer token, and enabled toggle. Put the literal placeholder <appid> in the URL where the Steam application ID should be substituted. Cyberia tries enabled APIs in their configured order and accepts only ZIP responses.

The ACCELA path is optional when automatic detection works. On Windows, set the path to ACCELA.exe if it is not found automatically. On Linux and macOS, Cyberia checks ~/.local/share/ACCELA/run.sh and ~/.local/share/ACCELA/ACCELA before checking PATH.

## Existing settings

Cyberia stores settings through Millennium's plugin configuration API. On first load, it attempts to import the previous backend/settings.json file before falling back to the bundled default API configuration.

## Download behavior

Downloads run in a detached worker so the Steam page remains responsive. The UI polls the worker for progress, and the Cancel action stops the active transfer or installation process. Each downloaded file is checked for a ZIP signature before ACCELA is launched.

## License

This project is provided as-is for educational and personal use. Ensure that use of external download services complies with their terms and with Steam's applicable terms.
