# Copyright Jerily LTD. All Rights Reserved.
# SPDX-FileCopyrightText: 2026 Neofytos Dimitriou (neo@jerily.cy)
# SPDX-License-Identifier: MIT.

# Register the package and load its dependencies.
package ifneeded ttrek-web-forum 1.1.3 [list source [file join $dir library ttrek-web-forum.tcl]]

# Locate the manifest without loading application services.
package ifneeded ttrek-web-forum::manifest 1.1.3 [list apply {{dir} {
    package require ttrek-web-core 0.2.6
    ::ttrek::web::core::register ttrek-web-forum $dir
    package provide ttrek-web-forum::manifest 1.1.3
}} $dir]

package ifneeded ttrek-web-forum::handler 1.0 [list source [file join $dir library handler.tcl]]
