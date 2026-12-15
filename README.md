# agente-escritorio-mac-check

**Before someone on your team lets an AI agent drive their Mac, know which apps can already see the screen and click for them, and decide per group.** Three small pieces, no dependencies beyond what ships with macOS:

- **`bin/mac-agent-check`**: a read-only inventory of the apps that have Screen Recording, Accessibility, Input Monitoring or Microphone on a Mac, the permissions a desktop agent such as ChatGPT's Skydive asks for. It opens the privacy databases with `sqlite3 -readonly` and never writes, resets or approves anything. Table or JSON lines, ready for your MDM's script results.
- **`bin/make-pppc-profile`**: writes a Privacy Preferences Policy Control profile for one app, with the bundle ID and code requirement read from the app installed on your Mac, in two modes: `block` (deny the four permissions) and `pilot` (let standard users approve Screen Recording; Accessibility stays with an administrator).
- **`politica/`**: a one-page usage policy template, in Spanish and English.

Article (Spanish, English and Portuguese): https://numoru.com/en/contributions/skydive-agentes-mac-empresa

Licence: Apache 2.0. Not affiliated with OpenAI, Apple or Google. Not legal advice.

## Why

On 14 December 2026 OpenAI started rolling out Skydive in the ChatGPT desktop app for macOS: it sees a live video of the whole screen and can click, type and navigate between apps, by voice or text. It is included for Pro users outside the EEA, the UK and Switzerland, and for ChatGPT Business Premium seats anywhere ChatGPT is available. To work it needs Screen Recording and Accessibility (and, optionally, the Microphone). Neither the announcement nor the help article describes admin controls for Skydive, so for now the company-side control is the Mac itself (MDM) and the contract.

## Use

```bash
# 1. Inventory (needs Full Disk Access for the terminal, or run as root from your MDM)
bin/mac-agent-check
bin/mac-agent-check --json --watch com.openai,com.anthropic,com.google

# 2. Find the exact app that asks for the permission (a helper app may have its own
#    bundle ID): System Settings > Privacy & Security, or the inventory above.

# 3. Generate a profile from the installed app, test it on one Mac, then scope it
bin/make-pppc-profile --app "/Applications/ChatGPT.app" --mode block --org "Your Company" > chatgpt-block.mobileconfig
```

Output of `mac-agent-check` (made-up apps):

```
SCOPE   PERMISSION         AUTH     MODIFIED             APP
system  Accessibility      denied   2025-12-13T04:26:40Z com.example.editor
system  Accessibility      allowed  2025-12-14T08:15:00Z com.openai.example   <-- watched
system  Screen Recording   allowed  2025-12-14T08:13:20Z com.openai.example   <-- watched
user    Microphone         allowed  2025-12-14T08:16:40Z com.openai.example   <-- watched

note: No MDM privacy overrides file (no PPPC profile installed)
```

Exit codes: `0` read something, `2` bad arguments, `3` nothing could be read (no Full Disk Access).

## What a profile can and cannot do

Apple's PPPC examples identify apps by bundle ID and code requirement, and show how to get the requirement with `codesign --display -r -`. A profile can deny these permissions. For Screen Recording, the documented way to open it up is `AllowStandardUserToSetSystemService`, which lets a standard user approve it; Apple documents no way to grant it silently. Check what your MDM accepts and always test on one Mac.

`examples/pppc-bloquear-ejemplo.mobileconfig` shows the `block` profile with placeholders. Do not deploy it as is: generate yours with `make-pppc-profile`.

## Limits

- **Reading the privacy database needs Full Disk Access.** That is macOS protecting it. Run the check from your MDM as root, or grant Full Disk Access to the terminal only while you run it.
- **The database layout is Apple's, not a public API.** The checker reads five columns that have been stable for years, but a macOS update could change them; it then says it could not read the database instead of guessing.
- **A profile controls the Mac, not the account.** Someone with a Premium seat can still use Skydive on a Mac you do not manage. Pair the profile with the usage policy and your contract.
- **This does not inspect what the agent does.** It tells you who has the permissions and lets you remove them. Logging actions is the vendor's side.

## Tests

```bash
./test/run.sh   # macOS: fixture databases, read-only check, profiles from Calculator.app
```

CI runs shellcheck and the tests on macOS runners on every change.

## Sources

- OpenAI, "Meet Skydive" (14 December 2026): https://openai.com/index/meet-skydive/
- OpenAI Help Center, "Using Skydive on your Mac": https://help.openai.com/en/articles/20001745-using-skydive-on-your-mac
- Apple Platform Deployment, "Privacy Preferences Policy Control custom payload examples": https://support.apple.com/guide/deployment/dep9ddb7e0b5/web
- Apple Platform Deployment, "Privacy Preferences Policy Control payload settings": https://support.apple.com/guide/deployment/privacy-preferences-policy-control-payload-dep38df53c2a/web
