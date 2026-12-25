# Copyright Jerily LTD. All Rights Reserved.
# SPDX-FileCopyrightText: 2026 Neofytos Dimitriou (neo@jerily.cy)
# SPDX-License-Identifier: BSD-3-Clause

# Load the forum package and its storage dependencies.
package require ttrek-web-components 0.1.0
package require -exact ttrek-web-forum::manifest 2.0.2
package require ttrek-web-forum::handler
package require ttrek-web-i18n 0.2.0
package require tpersist
package require ttrek-web-user 3.0.1
package require ksuid
package require cmark_gfm 0.1.1
package require topenapi
namespace eval ::ttrek::web::forum {
    variable root [file dirname [file dirname [info script]]]
    namespace import ::tpersist::db_*
}
source [file join $::ttrek::web::forum::root library validation.tcl]

# Create discussion tables during explicit site initialization.
proc ::ttrek::web::forum::initdb {connection} {
    variable root
    db_apply_schema $connection [file join $root sql schema.json] -additive true
    initialize_activity $connection
}

# Capture this site's settings and register each route before catch-all routes.
proc ::ttrek::web::forum::prepare_mount {args} {
    variable root
    set config [::ttrek::web::core::options {-store {} -user {} -files {} -prefix {} -layout-context {} -config {} -secret_config {}} {*}$args]
    ::ttrek::web::core::mount_secrets ttrek-web-forum $config
    dict unset config -secret_config
    set files [dict get $config -files]
    set defaults {
        prefix /forum title Forum master_template {} templates {} template_renderer {} properties {} widgets {} render_markdown {} assets_url {}
        page_size 20 body_max_length 10000 title_max_length 160 post_limit 30 moderation false posting_captcha false validate_templates true
        forum_allow_images true forum_include_editor true
    }
    foreach key {allow_post_files allow_reply_files} {dict set defaults $key [expr {$files ne {}}]}
    set settings [::ttrek::web::core::options $defaults {*}[dict get $config -config]]
    if {[dict get $config -store] eq {} || [dict get $config -user] eq {}} {error "-store and -user are required"}
    if {[dict get $config -prefix] eq {}} {dict set config -prefix [dict get $settings prefix]}
    foreach key {page_size body_max_length title_max_length post_limit} {
        if {![string is integer -strict [dict get $settings $key]] || [dict get $settings $key] < 1} {error "$key must be a positive integer"}
    }
    if {[dict get $settings page_size] > 100} {error "page_size must be at most 100"}
    foreach key {forum_allow_images forum_include_editor moderation posting_captcha allow_post_files allow_reply_files} {
        if {![string is boolean -strict [dict get $settings $key]]} {error "$key must be a boolean"}
        dict set settings $key [expr {!![dict get $settings $key]}]
    }
    if {$files ne {}} {
        package require ttrek-web-files
        if {[dict get $files -store -connection] ne [dict get $config -store -connection] ||
                [dict get $files -user] ne [dict get $config -user]} {
            error "Forum attachments require the same database connection and account mount."
        }
    } elseif {[dict get $settings allow_post_files] || [dict get $settings allow_reply_files]} {
        error "Supply a -files mount to enable forum attachments."
    }
    if {[dict get $settings posting_captcha]} {package require tcaptcha}
    set prefix [string trimright [dict get $config -prefix] /]
    if {![regexp {^(/[A-Za-z0-9_-]+)+$} $prefix]} {error "invalid forum prefix"}
    dict set config -prefix $prefix
    if {[dict get $settings assets_url] eq {}} {dict set settings assets_url $prefix/_assets}
    dict set settings assets_url [string trimright [dict get $settings assets_url] /]
    if {[dict get $settings template_renderer] eq {}} {
        dict set config -templates [prepare_templates $settings]
    }
    dict set config -config $settings
    dict set config -operations [request_operations $settings]
    return $config
}

# Register this mount's manifest routes on the supplied router.
proc ::ttrek::web::forum::mount {router context} {
    set options [::ttrek::web::core::mount_options $context]
    if {[dict exists $context dependencies ttrek-web-user]} {
        dict set options -user [dict get $context dependencies ttrek-web-user]
    }
    if {![dict exists $options -store] && [dict exists $options -user]} {
        dict set options -store [dict get $options -user -store]
    }
    set config [prepare_mount {*}$options]
    set prefix [dict get $config -prefix]
    set settings [dict get $config -config]
    # Check concrete URLs already claimed inside the parameterized routes.
    foreach path [list $prefix/topic/test $prefix/_assets/forum.css] {
        if {[dict get [$router match GET $path] statusCode] != 404} {error "forum prefix already handled"}
    }
    set manifest [::ttrek::web::core::manifest ttrek-web-forum]
    set plan [::ttrek::web::core::route_plan $manifest $prefix $config $settings]
    ::ttrek::web::core::install_component_routes $router
    ::ttrek::web::core::install $router $plan
    return [dict create service $config connection [dict get $config -store -connection] templates [dict getdef $config -templates {}] \
        member [dict create prefix $prefix request_service [list ::ttrek::web::forum::member_forum $config]]]
}

proc ::ttrek::web::forum::file_policy {project provider auth files} {
    return [list ::ttrek::web::forum::visible_file $auth $files]
}

# Send the browser to the canonical topic URL after a successful write.
proc ::ttrek::web::forum::redirect {location} {
    set result [::ttrek::web::core::response 303 {}]
    dict set result headers location $location
    return $result
}

# Expose expected validation errors without catching unexpected failures.
proc ::ttrek::web::forum::request_error {context message opts} {
    ::ttrek::web::core::response [lindex [dict get $opts -errorcode] 2] [::ttrek::web::i18n::error_text ttrek-web-forum $context $message $opts] {text/plain; charset=utf-8}
}

# Format stored Unix seconds in UTC, independent of the server's timezone.
proc ::ttrek::web::forum::timestamp {seconds} {
    dict create datetime [clock format $seconds -gmt 1 -format {%Y-%m-%dT%H:%M:%SZ}] \
        label [clock format $seconds -gmt 1 -format {%Y-%m-%d %H:%M UTC}]
}

# The host binds trusted widget providers. Cache repeated authors per render above.
# Providers own data access, escaping and markup; an unconfigured widget is empty.
proc ::ttrek::web::forum::render_widget {config name properties request context} {
    set widgets [dict get $config -config widgets]
    if {![dict exists $widgets $name]} {return {}}
    set command [dict get $widgets $name]
    if {$command eq {}} {return {}}
    {*}$command $properties $request $context
}

# Serve only the forum stylesheet; never accept a filesystem path.
proc ::ttrek::web::forum::asset {request context params} {
    variable root
    set name [dict get $params asset]
    if {$name eq "forum.css"} {
        set result [::ttrek::web::core::response 200 [::ttrek::web::core::read_text [file join $root assets $name]] {text/css; charset=utf-8}]
    } else {
        return [::ttrek::web::core::response 404 [::ttrek::web::i18n::display_message ttrek-web-forum $context {Asset not found.}] text/plain]
    }
    dict set result headers cache-control {public, max-age=3600}
    return $result
}
foreach module {storage attachments http render} {source [file join $::ttrek::web::forum::root library $module.tcl]}
package provide ttrek-web-forum 2.0.2

# Prepare the exact host/package composition without opening storage or mounting
# routes. Production hosts may skip validation after checking their artifact.
proc ::ttrek::web::forum::prepare_templates {{settings {}}} {
    package require jinja2
    variable root
    set settings [dict merge {master_template {} templates {} template_renderer {} validate_templates true} $settings]
    if {![string is boolean -strict [dict get $settings validate_templates]]} {error "validate_templates must be a boolean"}
    set templates [::ttrek::web::core::widget_templates]
    set names {layout-page.html.jinja forum.html.jinja}
    foreach filename [lsort [glob -directory [file join $root templates forum] *.html.jinja]] {
        lappend names forum/[file tail $filename]
    }
    foreach name $names {dict set templates $name [::ttrek::web::core::read_text [file join $root templates $name]]}
    if {[dict get $settings validate_templates]} {
        dict for {name text} $templates {::jinja2::validate $text -templates $templates -path $name}
    }
    set templates [dict merge $templates [dict get $settings templates]]
    if {[dict get $settings master_template] ne {}} {dict set templates layout-page.html.jinja [dict get $settings master_template]}
    if {[dict get $settings validate_templates]} {
        dict for {name text} $templates {::jinja2::validate $text -templates $templates -path $name}
    }
    return $templates
}

# Hosts may render by name without supplying template strings in mount options.
proc ::ttrek::web::forum::render_template {config name json} {
    set renderer [dict get $config -config template_renderer]
    if {$renderer ne {}} {return [{*}$renderer $name $json]}
    package require jinja2
    set templates [dict get $config -templates]
    ::jinja2::render [dict get $templates $name] $json -templates $templates -path $name
}
