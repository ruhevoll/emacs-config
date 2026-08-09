# Tars (Gemini by default; Grok API optional)

Conversational desk for Jacob that sees his org TODOs, week schedule, and
news headlines, and can create real `todo.org` tasks / calendar events from
chat.

## Setup (Gemini — default)

Key in `~/.emacs.d/local-secrets.el` (gitignored), or:

```bash
export GEMINI_API_KEY="..."
```

```elisp
(setq my/secretary-provider 'gemini
      my/secretary-model "gemini-2.5-flash"
      my/secretary-api-key "...")
```

### Optional: xAI Grok API

Chat subscription does **not** include API. Needs a separate key from
https://console.x.ai and pay-as-you-go credits:

```elisp
(setq my/secretary-provider 'xai
      my/secretary-model "grok-3-mini"
      my/secretary-xai-api-key "xai-...")
;; or: export XAI_API_KEY=...
```

## Use

- `SPC o s` or dashboard **Tars**
- `G` — greeting (uses live context)
- `RET` / `i` — type a message
- When it proposes actions: **`y`** apply · **`n`** dismiss
- `N` — session note ("I'm grinding on problem set 4")
- `c` — clear chat

## Examples

- "What's on my plate this week?"
- "Meeting with Stan Friday 2–3pm about QF club"
- "TODO: finish convex analysis homework by Thursday"
- "I want to block Tuesday morning for deep work on crypto notes"
- "Give me a real briefing on the news" — Tars pulls dates and summaries,
  not just headline titles, and calls out anything the day's stories have
  in common.

Tasks land in `~/Org/todo.org` under **Tasks** (same as calendar add).
