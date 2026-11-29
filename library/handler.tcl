namespace eval ::ttrek::web::forum {}

proc ::ttrek::web::forum::safe_interp_forum {prefix member services operation args} {
    if {![dict exists $services default]} {throw {TTREK DATA 404} "Forum is unavailable."}
    switch -- $operation {
        topics - replies {
            set required [expr {$operation eq "replies" ? 1 : 0}]
            if {[llength $args] == $required} {lappend args 1}
            set page [lindex $args end]
            if {[llength $args] != $required + 1 || ![string is integer -strict $page] || $page < 1 || $page > 10000} {
                throw {TTREK DATA 422} "Invalid forum page."
            }
        }
        topic {if {[llength $args] != 1} {throw {TTREK DATA 422} "Expected a topic ID."}}
        create_topic - reply {
            if {$member eq {}} {throw {TTREK DATA 403} "Sign in to post."}
            set fields [lindex $args end]
            if {[llength $args] != ($operation eq "reply" ? 2 : 1) || ![dict exists $fields body] ||
                ![dict exists $fields csrf] || ($operation eq "create_topic" && ![dict exists $fields title])} {
                throw {TTREK DATA 422} "Expected forum posting fields."
            }
        }
        default {throw {TTREK DATA 422} "Unknown forum operation."}
    }
    tailcall {*}[dict get $services default] $operation {*}$args
}

proc ::ttrek::web::forum::member_forum {config request context writable operation args} {
    set store [dict get $config -store]
    try {
        if {$operation in {reply create_topic}} {
            if {!$writable} {throw {TTREK DATA 403} "A writable member request is required."}
            set request [::ttrek::web::core::handler_form $request [lindex $args end]]
            if {$operation eq "reply"} {
                dict set request path "[dict get $config -prefix]/topic/[lindex $args 0]"
                set result [topic $config $request $context [dict create id [lindex $args 0]]]
            } else {
                dict set request path "[dict get $config -prefix]/new"
                set result [new $config $request $context {}]
            }
            if {[dict get $result statusCode] != 303} {
                throw [list TTREK DATA [dict get $result statusCode]] [string trim [dict get $result body]]
            }
            return [dict get $result headers location]
        }
        if {$operation eq "topics"} {
            set page [page_rows $config web_forum_topics [public_filter $store] [lindex $args 0]]
        } else {
            set id [lindex $args 0]
            validate_record_id topics $id
            set current [::ttrek::web::user::current_user [dict get $config -user] $request $context]
            set row [one $store web_forum_topics $id]
            if {$row eq {} || ![visible $config $current $row]} {throw {TTREK DATA 404} "Topic not found."}
            if {$operation eq "topic"} {return [dict filter $row key id title body author created_at locked status revision]}
            set page [page_rows $config web_forum_replies [reply_filter $config $current $id] [lindex $args 1] 1]
        }
        return [lmap row [dict get $page items] {dict filter $row key id topic title body author created_at locked status revision}]
    } trap {WEB} {message options} {
        throw [list TTREK DATA [lindex [dict get $options -errorcode] 2]] $message
    }
}

proc ::ttrek::web::forum::safe_interp_forum_sample {prefix writable operation args} {
    switch -- $operation {
        topics - replies {return {}}
        topic {return [dict create id [lindex $args 0] title Sample body Sample author member created_at 0 locked 0 status published revision 0]}
        default {
            if {!$writable} {throw {TTREK DATA 403} "A writable member request is required."}
            return "$prefix/topic/topic_000000000000000000000000001"
        }
    }
}
package provide ttrek-web-forum::handler 1.0
