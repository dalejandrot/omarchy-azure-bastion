# Azure Bastion for Omarchy

![Azure Bastion panel in the Omarchy bar](preview.png)

A bar widget for [Omarchy](https://omarchy.org) that manages connections to Azure VMs through
**[Azure Bastion](https://learn.microsoft.com/azure/bastion/bastion-overview)** native client support:

- **SSH** — opens a terminal running `az network bastion ssh` (Entra ID / AAD, SSH key or password).
- **Tunnels** — `az network bastion tunnel` in the background for any port (databases, HTTP, …), bound to `127.0.0.1`.
  Before connecting you can pick the **VM port** and the **local port**, and optionally save them.
- **RDP** — a tunnel to 3389 plus an RDP client (FreeRDP by default); the tunnel closes when the RDP window does.
- **az login session checks** — the token is verified on load, when the panel opens, every *N* minutes and before
  each connection. When the refresh token expired or was revoked, the icon turns red, a notification offers
  **Sign in**, and the pending connection resumes after `az login`.
- **Status at a glance** — the icon turns **green** (configurable) while a tunnel is up and **red** only on
  connection problems: a tunnel failed to open, dropped on its own, or the az session expired.
- **Import wizard** — lists your bastions and VMs (read-only) and writes the connections for you.
- English and Spanish UI, following *Setup › Language* in Omarchy. More languages: add `i18n/<code>.json`.

| Choose ports before a tunnel | Expired session or dropped tunnel | Spanish UI |
|---|---|---|
| ![Port editor](docs/screenshots/ports.png) | ![Expired session](docs/screenshots/expired.png) | ![Spanish UI](docs/screenshots/main-es.png) |

*Screenshots use fictional data (Contoso). Regenerate them with `docs/preview/render.sh`.*

## Requirements

| Dependency | Why |
|---|---|
| [Azure CLI](https://learn.microsoft.com/cli/azure/install-azure-cli) (`azure-cli`) | Everything Azure |
| `az extension add -n bastion` | `az network bastion ssh/tunnel` |
| `az extension add -n ssh` | Only for SSH with Entra ID (`"auth": "AAD"`) |
| `jq`, `ss` (iproute2), `setsid`, `timeout` | Backend (present on Omarchy) |
| `gum` | Import wizard (present on Omarchy) |
| `xfreerdp3` (`freerdp`) | RDP connections, or set another client in the settings |

On Azure: a Bastion with **Standard or Premium SKU** and **native client support** enabled
(plus **IP-based connection** if you use `targetIp`). Your account needs Reader on the Bastion, the VM and its NIC
(and *Virtual Machine Administrator/User Login* for Entra ID SSH). See
[Connect to a VM using the native client](https://learn.microsoft.com/azure/bastion/connect-vm-native-client-linux).

## Install

```bash
omarchy plugin add https://github.com/dalejandrot/omarchy-azure-bastion --enable
```

Update with `omarchy plugin update io.github.dalejandrot.azure-bastion`.

## Usage

1. Sign in once with `az login` (or press **l** in the panel).
2. Add connections: press **i** to import VMs from Azure, or **e** to edit the connections file.
3. Click a connection (or select it and press **enter**). SSH opens a terminal; tunnels and RDP ask for ports first.

| Key | Action |
|---|---|
| `j` / `k` | Move |
| `enter` | Connect / close the tunnel (tunnels ask for ports) |
| `esc` | Cancel the port editor / close the panel |
| `o` | Follow the selected tunnel's log |
| `r` | Check the az token now |
| `l` | `az login` |
| `e` | Edit the connections file |
| `i` | Import VMs from Azure |
| `x` | Close every tunnel |

## Configure

### Plugin settings (Omarchy plugin settings / `shell.json`)

| Setting | Default | Description |
|---|---|---|
| `configFile` | `~/.config/azure-bastion/connections.json` | Connections file |
| `authCheckMinutes` | `10` | Token check interval; `0` = only on open and before connecting |
| `authTimeoutSec` | `25` | Timeout of each token check |
| `loginMode` | `Browser` | `Browser` or `Device code` for `az login` |
| `askPorts` | `true` | Ask for VM/local ports before opening a tunnel |
| `localPortBase` | `50000` | Automatic local port = first free from base + (VM port % 1000) |
| `activeColor` | `Green` | Icon color with an active tunnel: `Green`, `Blue` (theme color2/color4) or `Accent` |
| `showCount` | `true` | Show the number of active tunnels next to the icon |
| `notifications` | `true` | Desktop notifications |
| `refreshMs` | `3000` | Panel refresh while open |
| `terminalCommand` | *(xdg-terminal-exec)* | Prefix to run a program in a terminal, e.g. `alacritty -e`, `kitty --` |
| `rdpClient` | *(xfreerdp3, xfreerdp)* | RDP client executable |
| `rdpArgs` | `/dynamic-resolution /cert:tofu +clipboard` | Arguments for every RDP connection |

Every setting can also be overridden with an environment variable (`AZBASTION_CONFIG`, `AZBASTION_PORT_BASE`,
`AZBASTION_LOGIN_MODE`, `AZBASTION_NOTIFY`, `AZBASTION_TERMINAL`, `AZBASTION_RDP_CLIENT`, `AZBASTION_RDP_ARGS`,
`AZBASTION_AUTH_TIMEOUT`, `AZBASTION_LANG`).

### Connections file

`defaults` applies to every connection; each connection can override any field.

```json
{
  "defaults": {
    "tenant": "contoso.onmicrosoft.com",
    "subscription": "00000000-0000-0000-0000-000000000000",
    "bastion": "bas-hub",
    "bastionResourceGroup": "rg-hub-network"
  },
  "connections": [
    { "name": "web-01", "type": "ssh", "group": "prod",
      "targetResourceId": "/subscriptions/…/resourceGroups/rg-web/providers/Microsoft.Compute/virtualMachines/web-01" },
    { "name": "jump-linux", "type": "ssh", "auth": "ssh-key", "username": "azureuser", "sshKey": "~/.ssh/id_ed25519",
      "targetIp": "10.10.1.4", "sshArgs": ["-L", "8080:localhost:80"] },
    { "name": "postgres", "type": "tunnel", "resourcePort": 5432, "port": 55432,
      "targetResourceId": "/subscriptions/…/virtualMachines/sql-01",
      "open": "notify-send 'Postgres on localhost:{port}'" },
    { "name": "dc-01", "type": "rdp", "username": "CONTOSO\\admin", "rdpArgs": ["/size:1920x1080"],
      "subscription": "11111111-1111-1111-1111-111111111111", "tenant": "fabrikam.onmicrosoft.com",
      "bastion": "bas-identity", "bastionResourceGroup": "rg-identity",
      "targetResourceId": "/subscriptions/…/virtualMachines/dc-01" }
  ]
}
```

| Field | Types | Description |
|---|---|---|
| `name` | all | Unique name shown in the panel |
| `type` | all | `ssh` (default), `tunnel`, `rdp` |
| `bastion`, `bastionResourceGroup` | all | The Bastion host to go through |
| `subscription`, `tenant` | all | Optional; for multi-subscription / multi-tenant setups |
| `targetResourceId` / `targetIp` | all | Target VM (resource id, or private IP with IP-based connection) |
| `group`, `description` | all | Display only |
| `auth` | ssh | `AAD` (default), `ssh-key`, `password` (asked in the terminal, never stored) |
| `username`, `sshKey`, `sshArgs` | ssh | User, private key, extra ssh arguments |
| `resourcePort`, `port` | tunnel, rdp | VM port and local port (free port chosen when `port` is missing) |
| `open` | tunnel | Command to run once the tunnel listens; `{port}` becomes the local port |
| `username`, `rdpArgs`, `closeOnExit` | rdp | RDP user, extra client arguments, close the tunnel with the window (`true`) |

Sovereign clouds work as usual: run `az cloud set --name AzureUSGovernment` (or `AzureChinaCloud`) before signing in.

### CLI

`bin/azbastion` works on its own: `status`, `auth-check [subscription] [tenant]`,
`connect <name> [--resource-port N] [--port N] [--save]`, `disconnect <name>`, `disconnect-all`, `login`, `edit`,
`logs <name>`, `discover`. Run `bin/azbastion --help` for details.

## Remove

```bash
bin/azbastion disconnect-all      # optional: close open tunnels first
omarchy plugin remove io.github.dalejandrot.azure-bastion
rm -rf ~/.config/azure-bastion ~/.cache/azure-bastion   # optional: your connections and the token-check cache
```

## Security and privacy

- The plugin never stores passwords or tokens. The session belongs to the Azure CLI (MSAL cache in `~/.azure`).
- Token checks run `az account get-access-token`, which only talks to Microsoft Entra ID when the access token needs renewing.
- Tunnels listen only on `127.0.0.1`. Tunnel state and logs live in `$XDG_RUNTIME_DIR/azure-bastion` (mode 0700).
- The import wizard only runs read operations (`az network bastion list`, `az vm list`).
- The connections file holds resource names and IDs only; it is never overwritten except by the import wizard
  and the **Save ports** action you trigger.
- The `open` command in a connection runs as your user — only put commands you trust there.

## Development

`test/run` runs the backend against a fake `az` (it never contacts Azure), checks the panel model with node and
validates the manifest with `omarchy plugin validate`.

## Español

La interfaz se muestra en español cuando Omarchy está en español (*Setup › Language*). Las traducciones están en
`i18n/es.json`.

## License

[MIT](LICENSE)
