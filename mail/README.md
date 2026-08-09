# Mail desk — school Gmail (priority) + optional Outlook

**School** (`@stonybrook.edu` Google Workspace) is the primary account.  
IMAP uses **OAuth2**; your browser handles **Stony Brook login + Duo** once.  
Personal **Outlook** is optional second account.

## Stack

| Layer | Tool |
|--------|------|
| Sync | mbsync (isync) + XOAUTH2 |
| Index | mu |
| UI | mu4e + custom `*mail*` desk |
| Send | msmtp (`sudo dnf install msmtp`) |
| Auth | `mail/bin/oauth2` |

## One-time setup (school first)

### 1. Account file

```bash
mkdir -p ~/.config/mail
cat > ~/.config/mail/account <<'EOF'
school_email=YOUR_NETID@stonybrook.edu
name=Your Name
# optional second account:
# outlook_email=you@outlook.com
EOF
```

### 2. Google Desktop OAuth client (required for school)

Google does not ship a public mail client id. You create a free one.

**Important — school accounts often cannot create Cloud projects**
(“must select a parent resource” / empty org picker). That is normal.

**Do this under a personal Google account** (free `@gmail.com` is fine),
*not* under `@stonybrook.edu`. The Cloud project is only a key factory.
When you authorize later, you still sign in as **school** (SSO + Duo).

1. Sign out of school Google / use a private window
2. Sign in at [console.cloud.google.com](https://console.cloud.google.com/) with **personal** Gmail
3. New Project → name `emacs-mail` → Create  
   (parent should be “No organization” / your personal account)
4. **APIs & Services → OAuth consent screen**
   - User type: **External**
   - App name: `Emacs mail`
   - **Test users → Add** your school address (`…@stonybrook.edu`)
5. **Credentials → Create credentials → OAuth client ID → Desktop app**
6. Copy client id + secret into:

```bash
cat > ~/.config/mail/google-client.json <<'EOF'
{
  "client_id": "YOUR_ID.apps.googleusercontent.com",
  "client_secret": "YOUR_SECRET"
}
EOF
chmod 600 ~/.config/mail/google-client.json
```

### 3. Generate mbsync / msmtp configs

```bash
~/.emacs.d/mail/bin/install-mail-config
```

### 4. Authorize school (SSO + Duo in browser)

```bash
~/.emacs.d/mail/bin/oauth2 authorize school YOUR_NETID@stonybrook.edu
```

Browser flow: **Google → Stony Brook page → password → Duo → Allow**.  
Tokens land in `~/.config/mail/oauth/school.json` (mode 600). Duo does **not** run on every sync.

### 5. Sync + index

```bash
mbsync -c ~/.config/mail/mbsyncrc school
mu init --maildir=~/.mail --my-address=YOUR_NETID@stonybrook.edu
# if you also have outlook:
# mu init --maildir=~/.mail --my-address=school@… --my-address=outlook@…
mu index
```

### 6. Send (msmtp)

Sending uses **msmtp** + the same OAuth tokens as IMAP.

Preferred (no root): a user-local install at `~/.local/bin/msmtp`  
(or system-wide: `sudo dnf install -y msmtp`).

In Emacs: mail desk → `c` → write message → **`C-c C-c`** to send  
(from school by default; switch mu4e context for Outlook).

### 7. Emacs

`SPC o m` or dashboard **Mail**.

| Key | Action |
|-----|--------|
| `1` / `2` / `3` | School / Outlook / All |
| `A` | Re-auth **school** |
| `O` | Re-auth Outlook |
| `U` | Sync current filter |
| `i` `u` `f` | Inbox / unread / flagged |
| `c` | Compose |
| `m` | Full mu4e |

## Outlook (optional, later)

```bash
# add outlook_email=… to ~/.config/mail/account
~/.emacs.d/mail/bin/install-mail-config
~/.emacs.d/mail/bin/oauth2 authorize outlook you@outlook.com
mbsync -c ~/.config/mail/mbsyncrc outlook
mu init --maildir=~/.mail --my-address=school@… --my-address=you@outlook.com
mu index
```

## Secrets (never commit)

| Path | Purpose |
|------|---------|
| `~/.config/mail/account` | addresses |
| `~/.config/mail/google-client.json` | Google OAuth client |
| `~/.config/mail/oauth/*.json` | refresh tokens |
| `~/.config/mail/mbsyncrc` | generated |
| `~/.config/msmtp/config` | generated |
| `~/.mail/school/` | maildir |

## Troubleshooting

- **Admin blocked IMAP** — enable IMAP in Gmail settings; if Workspace policy blocks it, IT must allow.
- **OAuth “access blocked”** — add yourself as a test user on the consent screen, or publish the app (internal/testing).
- **Duo every day** — refresh token missing/revoked; re-run `oauth2 authorize school`.
- **Wrong Sent/Trash folders** — Gmail labels may map differently; adjust `mu4e-*-folder` in `init-mail.el` after first sync (`ls ~/.mail/school`).
