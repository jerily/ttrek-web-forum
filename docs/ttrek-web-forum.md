# Forum commands

Mount accounts and forum. Reads follow the mounted forum’s visibility policy. The host supplies the session and tenant.

## forum topics ?page?

Returns a page of published, visible topics. `forum topic $id` returns one visible topic. `forum replies $id ?page?` returns that topic’s visible replies in posting order. Pages start at 1. Rows include `id`, `body`, `author`, `created_at`, `status` and `revision`. Topics also include `title` and `locked`.

## forum create_topic fields

Creates a topic on a writable signed-in POST. Supply a dictionary with `title`, `body` and the submitted `csrf` token. Use the forum form’s `captcha_id` and `captcha_answer` when posting CAPTCHA is enabled. Attachment settings, rate limits and moderation apply to both posting commands.

## forum reply topicId fields

Supply `body` and `csrf` with the same optional posting fields. A successful post returns the local browser URL. A hidden or inaccessible topic raises 404, a closed discussion raises 403, and a concurrent change can raise 409.

```tcl
set url [forum reply $topicId [dict create body $message csrf $submittedToken]]
return [redirect $url]
```
