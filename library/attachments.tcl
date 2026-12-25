proc ::ttrek::web::forum::allow_attachment {config action} {
    set setting [dict get {new allow_post_files reply allow_reply_files} $action]
    dict get $config -config $setting
}

# Link the owned, ready files in the same transaction as the topic or reply.
proc ::ttrek::web::forum::attach_files {config entry form} {
    foreach file [split [dict getdef $form attachment {}] ,] {
        ::ttrek::web::files::attach [dict get $config -files -store] [dict get $entry author] $file [dict get $entry id]
    }
}

proc ::ttrek::web::forum::attachment_rows {config id} {
    set files [dict get $config -files]
    set rows {}
    if {$files ne {}} {
        foreach file [::ttrek::web::files::attachments [dict get $files -store] $id] {
            set fields [::ttrek::web::files::item_fields $files $file]
            dict set fields image [list BOOL [::ttrek::web::files::resizable [dict get $file mime]]]
            lappend rows [list M $fields]
        }
    }
    list L $rows
}

# Files calls this for non-owners. A reply requires access to both it and its topic.
proc ::ttrek::web::forum::visible_file {auth files file request context} {
    set store [dict get $auth -store]
    set config [dict create -store $store]
    set current [::ttrek::web::user::current_user $auth $request $context]
    foreach target [::ttrek::web::files::targets $files [dict get $file id]] {
        if {[regexp {^reply_[0-9A-Za-z]{27}$} $target]} {
            set reply [one $store web_forum_replies $target]
            if {$reply eq {} || ![visible $config $current $reply]} {continue}
            set target [dict get $reply topic]
        }
        if {[regexp {^topic_[0-9A-Za-z]{27}$} $target]} {
            set topic [one $store web_forum_topics $target]
            if {$topic ne {} && [visible $config $current $topic]} {return 1}
        }
    }
    return 0
}
