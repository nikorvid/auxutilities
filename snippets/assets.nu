#!/usr/bin/env nu

# assets.nu — lint an asset folder, enforce a size budget, check PNG dimensions.
#
# Copy a line into a REPL, or run the whole file for live examples against this
# repository:
#     nu snippets/assets.nu
#
# Lines containing <placeholders> are commented out: edit, then uncomment.
#
# The commands come from ../mod.nu. In a bare REPL:
#     use C:\workspace2\auxutilities\mod.nu *

use ../mod.nu *

const root = (path self | path dirname | path dirname)

# ============================================================
# --- 1. lint an asset folder
# ============================================================
# Point this at art/audio, not at a project root: source and documentation
# extensions are skipped anyway, and .git/node_modules are pruned. A clean
# folder returns an empty list.
# aux-asset-lint <asset-dir>
print (aux-asset-lint $root | length)

# Every finding is `{file, rule, detail}`:
# aux-asset-lint <asset-dir> | select rule file detail

# ============================================================
# --- 2. rules, one at a time
# ============================================================
# rule == naming            stem must start alphanumeric, lowercase [a-z0-9._-]
# rule == extension         not in the asset allowlist
# rule == size              over the budget
# rule == png               not a readable PNG
# rule == power-of-two      width or height is not a power of two
# rule == unreadable        the file could not be opened

# aux-asset-lint <asset-dir> | where rule == 'naming'
# aux-asset-lint <asset-dir> | group-by rule

# ============================================================
# --- 3. size budget
# ============================================================
# --max-kb is per file; the default is 4096. Tighten it for UI art.
# aux-asset-lint <asset-dir> --max-kb 512
# aux-asset-lint <asset-dir> --max-kb 512 | where rule == 'size'

# ============================================================
# --- 4. PNG dimensions
# ============================================================
# Dimensions are read from the IHDR and a truncated PNG is reported as
# `rule: png`; a non-power-of-two size comes back as `rule: power-of-two` with
# `WxH` in the detail. There is no separate dimensions command.
# aux-asset-lint <asset-dir> | where rule in ['png' 'power-of-two']

# ============================================================
# --- 5. what is in the folder, by size
# ============================================================
# ls reports `size` as a filesize; convert before comparing with an int.
# ls <asset-dir> | where size > 1mb | sort-by size --reverse
# ls <asset-dir> | where size > 1mb | get name

# Notes:
# - An unreadable directory raises instead of reporting clean; an empty result
#   is a real pass.
# - Naming is checked on the stem only (the extension is separate).
