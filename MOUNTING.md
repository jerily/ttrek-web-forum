# Mounting ttrek-web-forum onto a site

The host owns the router, connection and account mount. The forum owns its
routes, templates and discussion tables. Mount configuration is captured by the
handlers, so separate workers and sites do not share an active global forum.

## Initialize and mount

Use the same account store and account mount for the forum. Initialize tables
once through an explicit maintenance step before serving requests:

```tcl
package require ttrek-web-forum
set router [::tpathexp::router]
::ttrek::web::user::initdb $connection $accountPolicy
::ttrek::web::forum::initdb $connection
set accountStore [::ttrek::web::user::create -connection $connection -config $accountPolicy]
set userOptions [dict create -store $accountStore -config $accountSettings]
set accountMount [::ttrek::web::user::mount $router [dict create options $userOptions]]
set accounts [dict get $accountMount service]
set dependencies [dict create ttrek-web-user $accounts]
set options [dict create -config [dict create title Discussions master_template $master]]
set context [dict create prefix /forum dependencies $dependencies options $options]
set forum [dict get [::ttrek::web::forum::mount $router $context] service]
```

Use the host's account policy for `$accountPolicy`, including the SQL dialect,
tenant, registered key handles, and email hash salt. Supply the account origin,
prefix, layout, and email settings in `$accountSettings`.

`$connection` is an autocommit tpersist connection (`-autobegin 0`). The account
store selects the tenant; forum queries use that same tenant. Each worker owns
its connection and registered Tink handles for the lifetime of its router.
`initdb` does not run inside `mount` or request handlers. Destroy the router,
unregister the worker's handles and close its connection during shutdown.

## Mount options

`mount router context` accepts a mount prefix, an `options` dictionary and a
`dependencies` dictionary. A `ttrek-web-user` dependency supplies the account
service and store. When supplying them directly, pass both in `options`.
The result contains `service`, `templates`, `connection` and `member`.

| Option | Meaning |
| --- | --- |
| `-store` | Required account store from `ttrek-web-user::create`. |
| `-user` | Required account mount from `ttrek-web-user::mount`, using the same store. |
| `-files` | Optional file library mount for topic and reply attachments. |
| `-prefix` | Non-root local path, default `/forum`. |
| `-layout-context` | Optional command prefix receiving the request and context once per full page. Returns a dictionary of typed template fields. |
| `-config` | Dictionary with `prefix`, `title`, `master_template`, `templates`, typed `properties`, named `widgets` callbacks, and limits below. |

`master_template` is trusted template source replacing `layout-page.html.jinja` for this
mount. `templates` maps template names to trusted source overrides. Overrides
are local to the mount and validated before routes are added. The master uses
`{% block body %}`. Templates receive `title`, `brand`, `prefix`, `view`,
`topic_title`, `topic_html`, `topic_profile_widget`, `action_url`, `login_url`, `csrf`, typed `signed_in`,
and typed `items`. Titles are escaped. `topic_html` and `items[].body_html`
contain cmark-gfm output with raw HTML and unsafe URLs disabled; only those
rendered fields are marked safe. Stored Markdown is never marked safe.
Creation times appear beside authors in UTC using semantic `<time>` elements.
Custom templates receive `topic_created_at_datetime` and `topic_created_at_label`,
and each item has `created_at_datetime` and `created_at_label`. The datetime is
ISO 8601 UTC; the label is `YYYY-MM-DD HH:MM UTC`. Existing records use their
stored creation time without a schema migration.
The forum currently has no dynamic host-context callback.

Mount the forum before catch-all routes and use a prefix that does not overlap
another package. The host maps `httpMethod` to `method`, preserves request
headers/body/path, and passes trusted connection context to:

```tcl
set response [$router dispatch $request $context]
```

The response contains `statusCode`, `headers` and `body`. Unexpected errors
propagate to the host, which should return a generic 500 without logging request
credentials. Expected account/validation failures return an HTTP status.

## Endpoints and access

| Path | Methods | Behavior |
| --- | --- | --- |
| `/forum`, `/forum/` | GET/HEAD | Public paginated topics; `?sort=newest` (default) or `?sort=activity`. |
| `/forum/new` | GET/HEAD, POST | New-thread form; POST requires `title body csrf`. |
| `/forum/topic/:id` | GET/HEAD, POST | Topic and chronological paginated replies; POST requires `body csrf`. |
| `/forum/_assets/:asset` | GET/HEAD | Bundled editor CSS/JavaScript; unknown names return 404. |

Paths are relative to the chosen prefix. Successful posts redirect with 303 to
the topic. An anonymous GET of the new-thread form redirects to the account
login route; anonymous POST is rejected. Logged-in members may create threads
and reply. Every POST checks the account mount's CSRF token and origin policy.
Pending verification, recovery and MFA sessions do not count as signed in.

Defaults are 160 characters per title, 10,000 per body, 20 items per page (maximum 100) and
30 posting attempts per account throttle window (default 15 minutes). Configure
`title_max_length`, `body_max_length`, `page_size` and `post_limit` in `-config`.
IDs use `topic_<ksuid>`, `reply_<ksuid>`, and
`moderation_<ksuid>`, with a 27-character KSUID after the prefix. Paths and
moderation-history topic filters require the matching resource prefix.
Reply redirects use `#reply_<ksuid>`, matching the rendered element ID.
Member profile URLs use `user_<ksuid>` account IDs supplied by `ttrek-web-user`. Public
author labels use the host-provided profile widget, with `Member` as the fallback.

Groups and permissions are supplied by `ttrek-web-user`; see the policy below.
Account setup, email delivery, session rotation and cookie configuration belong
to `ttrek-web-user`; see its [mounting guide](../ttrek-web-user/MOUNTING.md).

## File attachments

A bound file library enables attachments on both new topics and replies. Set
`allow_post_files=false` or `allow_reply_files=false` to disable a form’s picker. Each
enabled form lets a signed-in member upload or select up to 16 files from their
library. Members can remove a selection before submitting the form. The files
mount controls the accepted file types and upload size.
Readers can expand **Attachments** near a topic or reply’s author and date to
open each file by name. Images embedded in Markdown appear in the message.

Initialize the files schema during site setup. Use a dedicated library scope
for this forum and tenant, with the same connection and account mount as the
forum. This example enables topic attachments only.

```tcl
package require ttrek-web-forum
package require ttrek-web-files
::ttrek::web::files::initdb $connection
set files [::ttrek::web::files::create -storage-id forum-files -connection $connection -scope community-forum -bucket $bucket]
set library [dict get [::ttrek::web::files::mount $router [dict create prefix /forum/files options [dict create -user $accounts -store $files \
    -read-authorize [list ::ttrek::web::forum::visible_file $accounts $files]]]] service]
::ttrek::web::forum::mount $router [dict create options [dict create -store $accountStore -user $accounts -files $library \
    -config {allow_post_files true allow_reply_files false}]]
```

The optional `attachment` form field contains comma-separated file IDs. Saving checks
ownership and records all attachments in the posting transaction. File owners retain access
through their library. Other readers need access to the topic and, for a reply
attachment, the reply itself. Moderators can inspect files in the review queue.
Turning a setting off prevents new attachments on that form. Keep the files
mount bound to continue serving existing attachments.

## Editor configuration

Set `forum_include_editor=false` in `-config` to use a plain Markdown textarea on writing forms. The rich editor defaults to enabled. **Add files** works in either mode with a bound library. Set `forum_allow_images=false` to hide **Insert image** and suppress inline Markdown images. The built-in renderer applies that image policy. A supplied Markdown callback still validates the submission.

In `app.json`, set `master_template` to a filename under `templates/` to select a project layout. Omitting it inherits the application layout when available. Set it to `""` to use the package layout. The selected filename also determines the `layoutContexts` provider.

A native Tcl mount takes the master’s Jinja source in `master_template`. Keep the `body` block and include `{% include "page-assets.jinja" %}` in the head to render the assets registered for the page.

## Visual Markdown editor

The shared `markdown-editor` component in `ttrek-web-components` enhances a
`data-markdown-editor` textarea. On a rich writing form the mount registers the
bundle in `layout.css` and `layout.js`. Include `page-assets.jinja` in the head
of a custom master to render the registered assets once per page.

Use **Insert table** in topics and replies to edit GFM tables. When attachments and inline images are enabled, **Insert image** lets you choose an image from your library or upload one. Confirm the image and its alt text to insert it at the cursor. Click the image to replace it, edit its alt text, or remove it from the message.

Keep the master block `{% block body %}` and textarea name `body`. The editor
submits Markdown through the ordinary form with its CSRF field. Server checks
apply even if browser validation is bypassed. Existing plain-text bodies need no
schema migration. Editor source, tests and third-party licenses live in `ttrek-web-components`. Routes are registered one by one in `mount` with
separate index, new-topic, topic/reply and asset handlers.

The editor stylesheet supplies fallback colors for its border, background, text
and focus outline. Hosts may override the HSL theme variables used in
the shared editor stylesheet. Visual and source modes share
the same visible content-area styling.

## Request validation

`assets/operations.json` contains inline OpenAPI operations for each POST form.
Mounting applies configured limits and captures the resulting JSON. `topenapi`
0.2.0 validates required fields, types, lengths and allowed operations after
strict form decoding and CSRF verification. Unknown form fields are rejected.
Authorization, password checks, MFA replay and transactions remain in the handlers.
No credential-bearing validation diagnostics are returned to the browser.

## Shared widgets

`widgets` maps slot names to trusted command prefixes. The forum's `profile` slot
calls its provider with `properties request context`, where `properties` contains
`user_id`. Returned HTML is inserted into topic lists, topic author labels and
replies. A repeated author is rendered once per page; there is no global cache.
The provider owns escaping and privacy decisions. No callback means `Member`.

```tcl
set widgets [dict create profile [list ::ttrek::web::user::widget $accounts profile]]
::ttrek::web::forum::mount $router [dict create options [dict create -store $store -user $accounts \
    -config [dict create widgets $widgets]]]
```

The [WIDGETS.md contract](../ttrek-web-user/WIDGETS.md)
covers provider replacement, first-name display, template overrides and upgrades.
Custom forum templates can render `topic_profile_widget` and each item's
`profile_widget` with `safe`; all other ordinary text fields remain escaped.

## Permissions, approval, and audit history

Grant `forum.moderate` with `::ttrek::web::user::sync_access`. The forum checks the
current authenticated account for this permission on every moderation request.
An `admin` group has only the permissions explicitly granted to it.

Set `moderation true` in `-config` to hold **all** new topics and replies for
approval. Existing published content remains visible. Authors can see their own
pending submissions; other ordinary members cannot. Moderators can review them
at `/forum/moderation`, with topic/reply tabs. `?state=hidden` shows hidden posts;
`?state=rejected` shows rejected submissions. Only published, nonhidden topics
appear in public lists and public forum profiles.

`/forum/moderate/:kind/:id/:action` accepts `kind` = `topics` or `replies`.
Actions are `approve`, `reject`, `hide`, `restore`, `lock`, and `unlock`; locking
applies only to topics. GET displays a confirmation form; POST requires `csrf`,
`revision`, and a nonblank `reason` (at most 500 characters). Hidden content is
unavailable to ordinary users even by direct URL. Locked discussions reject new
replies on the server. Moderators see only applicable action links.

State changes and audit inserts commit together. Revision checks reject stale
forms, and posting is serialized against discussion locks. History records the
moderator account ID, UTC timestamp, target, action, before/after states and
reason. `/forum/moderation/history` is moderator-only and can filter `?topic=id`.
The package exposes no edit or deletion API for these records.

## Pagination and profiles

`?page=2` selects the next page. Lists, replies, queues, profiles and history all
use bounded SQL queries and counts with the same visibility filters. Sorting is
stable using creation time and ID; activity order uses the newest visible reply
creation time, falling back to topic creation. Hiding, restoring and approving
replies recomputes activity. The sort choice is retained in pagination links.

Author labels link to `/forum/member/:id`. The profile shows the account's public
name/handle and published discussions. Email and private profile fields are never
included. The provider widget still controls the author label's markup.

## Posting CAPTCHA

Set `posting_captcha true` in `-config` to require `tcaptcha` for both new topics
and replies. The default is false. The forum reuses `ttrek-web-user`'s expiring,
single-use challenge store, binding each challenge to the tenant, account mount,
forum mount, action, discussion path and browser session. Wrong, expired,
replayed or cross-session challenges cannot save a post. Checks happen after
CSRF validation and before the content transaction. Account settings
`captcha_ttl`, `captcha_length`, `captcha_letters`, `challenge_limit` and
`browse_limit` control challenge generation and throttling. Moderation actions
do not require a posting CAPTCHA.

## Styles and local images

The forum body loads `ttrek_cdn['ttrek-web-forum/assets/forum.css']` when the
host supplies it and falls back to `{{ assets }}/forum.css`. The stylesheet also
works with a custom master. Hosts load the editor CSS and JavaScript when
`editing` is true.

The optional `render_markdown` setting is a trusted command prefix accepting
Markdown and returning safe HTML. Bind `::ttrek::web::static::wiki::render_content` to
an `image_store` to share the site's local images. It validates submissions
before saving. Expected renderer errors use `{WEB CONTENT status}`. The host
serves the inventory with the static package's `serve_image` handler.

The author index requires `web_forum_topics.author` to be `varchar(255)`.
Databases with unbounded text in that column need a separate schema change before
initialization. Run `initdb` explicitly to add state, audit and activity columns
and indexes. This preserves stored message bodies. Existing
content defaults to published and visible. Neither mounting nor requests create
schema. Activity is maintained in posting/moderation transactions.

The main `forum.html.jinja` template composes literal includes from `templates/forum/`.
Hosts can override individual entries such as `forum/posts.html.jinja` or
`forum/compose.html.jinja` through the mount's `templates` dictionary. All bundled
partials and overrides are validated together before routes are registered.

## Build-time template validation

`::ttrek::web::forum::prepare_templates settings` returns the same template dictionary used
by the mount, without opening a database, creating keys, connecting middleware,
or registering routes. Supply the mount's `master_template` and `templates`
settings to validate both the package defaults and their composition with the
host layout during packaging/CI.

Validation defaults to `true`. After validating the exact deployed templates,
pass `validate_templates false` in the mount's `-config` to skip repeated
validation in production workers. The template strings are still loaded and
composed normally; rendering and escaping are unchanged. Development hosts can
keep the default validation behavior. This option does not cache compiled templates.

Forum declares no private inputs. Omit `-secret_config` or pass an empty
dictionary. Forum rejects any supplied keys. Configure account credentials
on the User mount and pass its prepared service to Forum.

## Generated app handlers

Read the package’s command signatures, permissions, and examples in the [handler command reference](docs/ttrek-web-forum.md).
