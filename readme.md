# ttrek-web-forum

Licensed under the [BSD 3-Clause License](LICENSE).

A community discussion package with paginated topics and replies, public author
profiles, optional approval before publication, and optional posting CAPTCHA.
Moderators can approve/reject submissions, hide/restore topics and replies, and
lock/unlock discussions. Every moderation action records who acted, when, and
why. Permission checks and CSRF protection apply on the server.

Bodies are Markdown, rendered with raw HTML and unsafe links disabled. The forum
includes a visual/source editor and responsive styling that also works inside a
host's shared layout. Sites can enable a file picker for new topics and replies
independently with `allow_post_files` and `allow_reply_files`. Both default to
false. See [File attachments](MOUNTING.md#file-attachments) for the mount setup.

The installed manifest exports `forum/recent_discussions` for use with
`ttrek-web-widgets`. A page can select `{forum/recent_discussions {limit 5}}`.
The public widget reads the current tenant's visible, published topics in one
query, newest activity first, and links through this mount's prefix. The limit
defaults to 5 and accepts 1 through 20.

```tcl
package require ttrek-web-forum
::ttrek::web::forum::initdb $connection
set options [dict create -config [dict create master_template $siteMaster]]
set context [dict create prefix /forum dependencies [dict create ttrek-web-user $accounts] options $options]
set forum [dict get [::ttrek::web::forum::mount $router $context] service]
```

`$accounts` is the `service` value returned by `::ttrek::web::user::mount`. The forum deliberately depends on ttrek-web-user's identity, CSRF,
rate-limit and typed persistence helpers. Tenant/connection/key lifecycle belongs
to the host. `initdb` is explicit and must precede serving requests.

Routes: GET `/forum` and `/forum/`; GET/POST `/forum/new`; GET/POST
`/forum/topic/:id`. POST new requires `title body csrf`; POST reply requires
`body csrf`. IDs use `ksuid-tcl` with a resource prefix: `topic_<ksuid>`,
`reply_<ksuid>`, and `moderation_<ksuid>`. Topic routes and moderation actions
validate the prefix for the requested resource. Posts are limited to 10000
characters and titles to 160; members are limited to 30 posting attempts per
15 minutes. Public author
labels use the host-provided profile widget, with `Member` as the fallback. Anonymous
GET of the new-thread form redirects to login; anonymous POST is rejected.
Topics, replies and discussion lists show creation dates and times in UTC.

Configuration accepts `prefix`, `title`, `master_template`, named `templates`,
typed template `properties`, named `widgets` callbacks, `page_size` (20), `body_max_length` (10000),
`title_max_length` (160), `post_limit` (30), `moderation` (false), and
`posting_captcha` (false). Limits above are defaults.
The master defines `{% block body %}`. See [MOUNTING.md](MOUNTING.md) for the complete mounting contract.

Install with `ttrek install -y ttrek-web-forum`; it includes `ttrek-web-user` and its native
dependencies. A source checkout can also be installed with CMake or added to
`TCLLIBPATH`.

Rich writing forms register the `markdown-editor` bundle from `ttrek-web-components`. A custom master renders the page's registered assets with `{% include "page-assets.jinja" %}` in its head. The default master already includes it. A visitor without JavaScript can submit the ordinary Markdown textarea.

Load the editor with the `markdown-editor` bundle.

Request schemas use `topenapi` 0.2.0; see `assets/operations.json` and the mounting guide.

For reusable profile widgets, see the [widget contract](../ttrek-web-user/WIDGETS.md)
and the host-wiring example in [MOUNTING.md](MOUNTING.md).

Mount configuration accepts `assets_url` to supply the browser-asset base URL,
for example `https://cdn.example/cdn/forum/_assets`.
Templates receive this value as `assets`; the default is the mount prefix plus
`/_assets`, and local asset routes remain available. The host is responsible for
uploading these files and allowing the CDN in its content security policy.

## Ordering and moderation

The topic list defaults to **Newest topics**. Visitors can choose **Latest
activity**, based on the newest visible approved reply, or the topic's creation
time when there are no replies. Pending/hidden replies do not bump a discussion.
Replies run oldest first. Pagination preserves the selected order.

Grant `forum.moderate` through `ttrek-web-user` groups/permissions. Moderators see the
pending queue, hidden posts, and audit history, plus conditional action links.
Actions open a reason form and only change state on a CSRF-protected POST.
Approval, visibility, and locking are separate states: restoring a hidden pending
post does not publish it. No hard-delete operation is exposed.

See [MOUNTING.md](MOUNTING.md) for settings, routes, schema initialization,
CAPTCHA policy, image renderer integration, and permission setup.

## Deferred loading

`::ttrek::web::core::manifest ttrek-web-forum` reads [app.json](app.json) without loading
the application handlers. Pass the manifest, prefix and mount configuration to
`::ttrek::web::core::route_plan` to resolve bindings, middleware, and routes.

`::ttrek::web::forum::prepare_mount` accepts the same options as `mount`, without the
router argument, and prepares resources without registering routes. The normal
`mount` procedure uses the same route definitions. Keep the returned configuration
for the mount's lifetime; a lazy dispatcher prepares it once on first use.
Forum accepts only an empty or omitted `-secret_config`. Supply credentials to the User mount.

The `template_renderer` entry in `-config` accepts a trusted command prefix. It
receives `name json` (plus an optional override dictionary for static content)
and returns rendered HTML. When supplied, mounting does not read template files
or embed template strings in the configuration. The host owns rendering caches
and must validate the complete package/layout composition during packaging/CI.
The existing `master_template`, `templates`, and `prepare_templates` APIs remain
available for compatibility and artifact validation.

## Browser assets

The `cdn.files` list in [app.json](app.json) registers the browser files under `assets/`. The host supplies the package URLs in `ttrek_cdn`. Standalone templates retain the original local routes. Register new imports and stylesheets with their sibling files and release a new package version when the bytes change.
