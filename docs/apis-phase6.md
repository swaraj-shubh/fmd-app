# Phase 6 APIs (proposed: the backend does not have these)

Explore, chats and FMD AI. Only the demo backend answers them; the screens appear only in demo builds.

| Method and path | Notes |
|---|---|
| `GET /explore/feed?tab=foryou|following&q=` | Public. `{posts, can_post}` |
| `GET /explore/moments`, `/explore/topics`, `/explore/clips` | Public |
| `GET /explore/posts/{id}/comments`, `POST` same `{text}` | Posting a comment needs sign-in |
| `POST /explore/posts` (multipart `file`, `caption`) | **Verified dentists and clinic owners only** (403) |
| `GET /explore/feed?by=<creator or FMD dentist id>` and `?tab=saved` / `mine` | A dentist's posts for their profile; your saved posts; your own |
| `GET /explore/creators/{id}` | `{following, posts, followers}` for a profile |
| `GET /me/following`, `GET /me/saved-dentists`, `POST /me/saved-dentists/{publicId}` (toggle) | Your own lists, private |
| `PATCH /me/cover {image}` | Your profile cover (a picture, or null) |
| `POST /explore/posts/{id}/like` / `keep`, `/explore/clips/{id}/like`, `/explore/creators/{id}/follow`, `/explore/moments/{creator}/seen` | Toggle / mark |
| `GET /me/chats`, `POST /me/chats {creator_id}`, `GET /me/chats/{id}`, `POST /me/chats/{id}/messages {text}` | Own chats only. The demo answers with a canned reply |
| `POST /assistant/messages {text, conversation_id?}` | Returns the conversation |
| `GET`/`DELETE /assistant/conversations[/{id}]` | |

## Safety rules the server must enforce (not the app)

- Urgent symptoms (swelling of face, jaw, neck or eye; trouble breathing or swallowing; heavy bleeding; a
  knocked-out or broken tooth; accident; fever with tooth pain) → "contact a dentist today" / 112.
- No medicines or doses, no diagnosis, the "not a diagnosis" line on every answer.
- Reply buttons only open FMD screens. Conversations are health data: consent and deletion (DPDP Act).
- Posts: only verified creators; moderation (hide, report, block) before real users; no paid or sponsored posts.
- The escalation and refusal wording needs review by a dental professional before launch.

The demo's replies are scripted (`lib/core/api/demo/assistant_script.dart`, ported from the website).
Not built: AI languages other than English, voice and attachments, report/block, students and company accounts,
the clinic's side of chats.
