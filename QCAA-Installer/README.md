# QCAA Agent Installer

```
================================================================================

   ██████╗  ██████╗ █████╗  █████╗     ██╗███╗   ██╗███████╗████████╗ █████╗ ██╗     ██╗     ███████╗██████╗
  ██╔═══██╗██╔════╝██╔══██╗██╔══██╗    ██║████╗  ██║██╔════╝╚══██╔══╝██╔══██╗██║     ██║     ██╔════╝██╔══██╗
  ██║   ██║██║     ███████║███████║    ██║██╔██╗ ██║███████╗   ██║   ███████║██║     ██║     █████╗  ██████╔╝
  ██║▄▄ ██║██║     ██╔══██║██╔══██║    ██║██║╚██╗██║╚════██║   ██║   ██╔══██║██║     ██║     ██╔══╝  ██╔══██╗
  ╚██████╔╝╚██████╗██║  ██║██║  ██║    ██║██║ ╚████║███████║   ██║   ██║  ██║███████╗███████╗███████╗██║  ██║
   ╚══▀▀═╝  ╚═════╝╚═╝  ╚═╝╚═╝  ╚═╝    ╚═╝╚═╝  ╚═══╝╚══════╝   ╚═╝   ╚═╝  ╚═╝╚══════╝╚══════╝╚══════╝╚═╝  ╚═╝

                           Qatar Civil Aviation Authority — System Support
                                       Agent Installer  v1.0.0

================================================================================
```

A config-driven PowerShell tool for the QCAA system support team. It automates
the installation of security, monitoring and asset-inventory agents on new and
existing Windows VMs from a shared SCCM folder.

---

## 1. What this tool does

- Presents a branded, menu-driven console interface.
- Installs agents in **priority bundles** (P1.A, P1.B, P2, P3), all enabled
  agents at once, or any **custom selection** you pick.
- Runs **preflight checks** (admin rights, OS, disk, share reachability, etc.)
  before doing anything.
- For each agent: pre-checks if it is already installed (and skips if so),
  copies the installer from the share to local disk, runs it, enforces a
  timeout, and **verifies** the result (service / registry / file / process).
- Writes a full **log** (human-readable transcript + structured JSON) for every
  run.
- Lets you **manage the agent catalogue** (add / edit / enable / disable /
  delete agents and change settings) entirely from the menu — no code edits.

Everything the tool knows about agents lives in `config.json`. The script never
hard-codes agent names; adding a new agent is just a new JSON entry (or a few
prompts in the Management menu).

---

## 2. How to launch

1. Copy the entire `QCAA-Installer` folder to (or run it directly from) the
   shared SCCM folder.
2. **Double-click `Launch-QCAA-Installer.bat`.**
3. Approve the User Account Control (UAC) prompt — the tool needs Administrator
   rights and will request elevation automatically.
4. Review the preflight checklist, press a key, and use the menu.

> Requirements: Windows 10 / Server 2016 or newer, Windows PowerShell 5.1 (or
> PowerShell 7). No additional software, modules or internet access is required
> for the tool itself (individual agents may need the share and/or internet).

The launcher runs:

```
powershell.exe -ExecutionPolicy Bypass -NoProfile -File "QCAA-Installer.ps1"
```

`-ExecutionPolicy Bypass` applies to that single process only; it does **not**
change the machine's execution policy.

---

## 3. Priority groups

| Bundle | Owner | Description        | Agents                                         |
|--------|-------|--------------------|------------------------------------------------|
| P1.A   | QCAA  | Core security      | TrendMicro, RSA NetWitness, Sysmon, Illumio    |
| P1.B   | NCSA  | Mandatory          | Elastic EDR, Tenable Nessus                    |
| P2     | QCAA  | Standard           | Veritas NetBackup, Tripwire, SCCM, ITAM UCMDB  |
| P3     | QCAA  | Optional           | Dynatrace, Nexthink, NOC (SMAX)                |

Bundle counts shown in the menu are computed live from `config.json`, so they
always reflect the current (enabled) catalogue.

---

## 4. Menu reference

| Option | Action |
|--------|--------|
| 1–4    | Install a priority bundle (enabled agents only). |
| 5      | Install **all** enabled agents. |
| 6      | Select individual agents to install (toggle, then install). |
| 7      | Verify installation status of every agent — **no changes made**. |
| 8      | Management / Settings (see below). |
| 9      | View past run logs. |
| 0      | About / Help. |
| Q      | Quit. |

When you start a bundle/custom install, the tool:

1. Shows a preview of what will be installed and asks you to confirm.
2. Prompts (masked) for any required inputs **up front** (e.g. enrollment
   tokens, license keys), so the run does not stop halfway to ask.
3. Resolves install order from `dependsOn` (and detects circular dependencies).
4. Installs each agent with a live status block, then prints a summary table.

---

## 5. Management menu (option 8)

| Option | Action |
|--------|--------|
| 1  | Change the shared folder path. |
| 2  | Change the local staging path. |
| 3  | Change log retention (days). |
| 4  | List all agents in a table. |
| 5  | Add a new agent (guided prompts, with JSON preview). |
| 6  | Edit an existing agent field-by-field. |
| 7  | Enable / disable an agent. |
| 8  | Delete an agent (must re-type the agent ID to confirm). |
| 9  | Test share connectivity. |
| 10 | Validate that every agent's installer path exists on the share. |
| 11 | Export the config to a file. |
| 12 | Import a config from a file (validated before it replaces the current one). |
| 13 | Reset the config to the built-in default (13 agents). |

Every change is validated against the schema before it is saved; an invalid
edit is rejected rather than written to disk.

### Adding a new agent

Choose **8 → 5** and answer the prompts:

```
  Agent ID (short, no spaces):                   > newedr
  Display name:                                  > New EDR Agent
  Priority [P1.A / P1.B / P2 / P3]:              > P2
  Owner (QCAA / NCSA / other):                   > QCAA
  Category (...):                                > Security
  Folder path on share (relative):               > P2-QCAA/NewEDR
  Installer filename:                            > install.ps1
  Installer type [powershell / msi / exe]:       > powershell
  Default arguments (blank for none):            >
  Requires runtime input? [y/N]:                 > y
    Placeholder name:                            > TOKEN
    Prompt text:                                 > New EDR enrollment token
    Add another input? [y/N]:                    > n
  Verification method [service/registry/file/process]: > service
  Verification value:                            > NewEDRSvc
  Timeout (seconds):                             > 600
  Requires reboot? [y/N]:                        > n
  Depends on other agents? (comma-separated IDs): >
  Notes:                                         > Newly procured EDR
  Enabled? [Y/n]:                                > y
```

It then shows the JSON it will add and asks you to confirm.

---

## 6. Editing `config.json` by hand

`config.json` is the single source of truth. You can edit it directly if you
prefer — the tool validates it on startup and will refuse to run (with a clear
message and the file's last-modified time) if it is malformed.

### Schema

```jsonc
{
  "meta":     { "version": "1.0.0", "lastModified": "...", "organization": "..." },
  "settings": {
    "shareRoot":                "\\\\SCCM-Server\\Agents",   // UNC root of the agent share
    "localStagingPath":         "C:\\Windows\\Temp\\QCAA-Installer",
    "logRetentionDays":         30,
    "defaultTimeoutSeconds":    600,
    "copyToLocalBeforeInstall": true
  },
  "agents": [
    {
      "id":            "trendmicro",          // unique, short, no spaces
      "name":          "TrendMicro Agent",
      "priority":      "P1.A",                // P1.A | P1.B | P2 | P3
      "owner":         "QCAA",
      "category":      "Security",
      "folderPath":    "P1A-QCAA/TrendMicro", // relative to shareRoot
      "installerName": "install.ps1",
      "installerType": "powershell",          // powershell | msi | exe
      "arguments":     "",                    // extra args; ##NAME## tokens are substituted
      "requiresInput": {                       // prompted (masked) at runtime
        "TOKEN": "Enrollment token"
      },
      "verify":        { "method": "service", "value": "TMBMServer" }, // service|registry|file|process
      "timeoutSeconds": 600,
      "requiresReboot": false,
      "dependsOn":     [],                     // array of agent ids installed first
      "enabled":       true,
      "notes":         "Endpoint security agent"
    }
  ]
}
```

**Field rules**

- `installerType` must be one of `powershell`, `msi`, `exe`.
- `verify.method` must be one of `service`, `registry`, `file`, `process`;
  `verify.value` is the service name, registry path (`HKLM:\...`), file path, or
  process name.
- `requiresInput` is a map of `PLACEHOLDER -> prompt text`. At runtime the
  operator is prompted (masked) and the value is:
  - passed to PowerShell installers as a **named parameter** (`-PLACEHOLDER`), and
  - substituted into MSI/EXE `arguments` wherever `##PLACEHOLDER##` appears.
- `dependsOn` lists agent ids that must be installed first. Circular
  dependencies are detected and reported.
- `enabled: false` removes the agent from bundle / "all" installs but it stays
  visible in custom selection.

### Expected share layout

```
\\SCCM-Server\Agents\
├── config.json (optional copy)
├── P1A-QCAA\{TrendMicro,RSA-NetWitness,Sysmon,Illumio}\...
├── P1B-NCSA\{Elastic-EDR,Tenable}\...
├── P2-QCAA\{Veritas,Tripwire,SCCM,ITAM}\...
└── P3-QCAA\{Dynatrace,NexThink,NOC}\...
```

PowerShell wrapper installers that take input should declare matching
parameters, e.g. Tenable's `install.ps1`:

```powershell
param([string]$KEY)
# ... use $KEY ...
```

---

## 7. Logs

Each run creates a timestamped folder under `logs/`:

```
logs/2026-05-21_14-32-15/
├── run.log              # human-readable transcript of the whole run
├── run.json             # structured result, one entry per agent
├── <id>.out.log         # captured stdout per agent
├── <id>.err.log         # captured stderr per agent
└── msi_<id>.log         # verbose MSI log (for msi agents)
```

Browse them from the menu (**option 9**) or open them directly. Folders older
than `settings.logRetentionDays` are deleted automatically at startup.

`run.json` summary block:

```json
"summary": { "total": 4, "succeeded": 3, "skipped": 0, "failed": 1, "totalDurationSeconds": 243 }
```

---

## 8. Common errors and fixes

| Symptom | Likely cause | Fix |
|---------|--------------|-----|
| "Cannot continue: configuration could not be loaded" | `config.json` missing or malformed | Restore the file or use a backup; the message shows the last-modified time. |
| Share path check is **red** | Share unreachable / no permission | Fix `shareRoot` (Management → 1), check network and share permissions, or continue offline. |
| Agent shows **MISSING** after install | Service name in `verify.value` is wrong, or the install genuinely failed | Confirm the real service name (`Get-Service`), update `verify.value`, check `<id>.err.log` and `msi_<id>.log`. |
| MSI exit code **1603** | Fatal MSI error (often permissions, prior partial install, or bad arguments) | Review `msi_<id>.log`; ensure you are elevated; remove any partial install. |
| MSI exit code **1618** | Another installation is in progress | Wait for the other installer (or Windows Update) to finish, then retry. |
| MSI exit code **3010 / 1641** | Success, **reboot required** | Reboot the VM; the agent is installed. |
| Installer **TIMEOUT** | Installer ran longer than `timeoutSeconds` | Increase the agent's `timeoutSeconds` (Management → 6), confirm the installer is silent. |
| "Installer not found" | `folderPath` / `installerName` wrong, or file missing on share | Use Management → 10 to validate all paths; fix the offending entry. |
| Garbled box / banner characters | Console not interpreting UTF-8 / ANSI | Use Windows Terminal or a modern console; the tool enables virtual-terminal mode automatically where possible. |

Re-running on a fully-installed machine is safe: every already-present agent is
reported as **SKIPPED** and nothing is reinstalled.

---

## 9. Support

- **System Support team lead:** _<add name / email / phone here>_
- **Share location:** `\\SCCM-Server\Agents` (configurable)
- Attach the relevant `logs/<timestamp>/` folder when raising an issue.
