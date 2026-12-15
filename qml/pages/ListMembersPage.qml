import QtQuick 2.2
import Sailfish.Silica 1.0
import "../lib/API.js" as Logic

// The accounts in one list (GET /api/v1/lists/:id/accounts), with their
// profile picture and when they were last active. Mastodon tells the date
// of an account's latest toot, so that is what "last active" means here.
// Opened from the Lists page with "Edit list"; tap a member for the profile,
// press and hold to remove the member from the list.
Page {
    id: listMembersPage

    property string listId: ""
    property string listTitle: ""
    property bool loading: false
    property bool loadFailed: false

    allowedOrientations: Orientation.All

    // Tells the Lists page that accounts were added (delta > 0) or removed
    signal membersChanged(string listId, int delta)

    // "Last active" from Mastodon's last_status_at (a date, sometimes a full time)
    function lastActiveText(lastStatusAt) {
        if (!lastStatusAt)
            return qsTr("No toots yet")
        var p = String(lastStatusAt).substring(0, 10).split("-")
        var day = new Date(parseInt(p[0], 10), parseInt(p[1], 10) - 1, parseInt(p[2], 10))
        if (isNaN(day.getTime()))
            return ""
        var now = new Date()
        var today = new Date(now.getFullYear(), now.getMonth(), now.getDate())
        var days = Math.round((today.getTime() - day.getTime()) / (24 * 60 * 60 * 1000))
        if (days <= 0)
            return qsTr("Last active today")
        if (days === 1)
            return qsTr("Last active yesterday")
        if (days < 30)
            return qsTr("Last active %n day(s) ago", "", days)
        return qsTr("Last active %1").arg(Qt.formatDate(day, Qt.DefaultLocaleShortDate))
    }

    SilicaListView {
        id: memberList
        anchors.fill: parent
        model: ListModel { id: memberModel }

        header: PageHeader {
            title: listMembersPage.listTitle
            description: qsTr("Members")
        }

        PullDownMenu {
            MenuItem {
                text: qsTr("Add user to list")
                onClicked: {
                    var ids = []
                    for (var i = 0; i < memberModel.count; i++)
                        ids.push(String(memberModel.get(i).account_id))
                    var page = pageStack.push(Qt.resolvedUrl("AddMembersPage.qml"), {
                                                  "listTitle": listMembersPage.listTitle,
                                                  "memberIds": ids
                                              })
                    page.accountsChosen.connect(listMembersPage.addMembers)
                }
            }
            MenuItem {
                text: qsTr("Reload")
                onClicked: listMembersPage.reload()
            }
        }

        // Confirmation for removing an account from the list
        RemorseItem {
            id: remorseRemove
        }

        delegate: ListItem {
            id: delegate

            contentHeight: Math.max(avatar.height, memberInfo.height) + Theme.paddingMedium * 2

            Image {
                id: avatar
                width: Theme.iconSizeMedium
                height: width
                asynchronous: true
                fillMode: Image.PreserveAspectCrop
                sourceSize.width: width
                sourceSize.height: height
                source: model.account_avatar
                anchors {
                    left: parent.left
                    leftMargin: Theme.horizontalPageMargin
                    verticalCenter: parent.verticalCenter
                }

                // Shown while the picture loads, or when there is none
                Icon {
                    visible: avatar.status !== Image.Ready
                    source: "image://theme/icon-m-person"
                    anchors.centerIn: parent
                }
            }

            Column {
                id: memberInfo
                anchors {
                    left: avatar.right
                    leftMargin: Theme.paddingLarge
                    right: parent.right
                    rightMargin: Theme.horizontalPageMargin
                    verticalCenter: parent.verticalCenter
                }

                Label {
                    width: parent.width
                    text: model.account_display_name ? model.account_display_name : model.account_username
                    color: delegate.highlighted ? Theme.highlightColor : Theme.primaryColor
                    font.pixelSize: Theme.fontSizeSmall
                    truncationMode: TruncationMode.Fade
                }

                Label {
                    width: parent.width
                    text: "@" + model.account_acct
                    color: delegate.highlighted ? Theme.secondaryHighlightColor : Theme.secondaryColor
                    font.pixelSize: Theme.fontSizeExtraSmall
                    truncationMode: TruncationMode.Fade
                }

                Label {
                    width: parent.width
                    text: listMembersPage.lastActiveText(model.account_last_status_at)
                    color: delegate.highlighted ? Theme.secondaryHighlightColor : Theme.secondaryColor
                    font.pixelSize: Theme.fontSizeExtraSmall
                    truncationMode: TruncationMode.Fade
                }
            }

            // Press and hold: remove the account from the list
            menu: ContextMenu {
                MenuItem {
                    text: qsTr("Remove user from list")
                    onClicked: {
                        var accountId = model.account_id
                        remorseRemove.execute(delegate, qsTr("Removing user"), function() {
                            memberWorker.sendMessage({
                                                         "conf": Logic.conf,
                                                         "method": "DELETE",
                                                         "params": [],
                                                         "action": "lists/" + listMembersPage.listId
                                                                   + "/accounts?account_ids%5B%5D=" + accountId
                                                     })
                        })
                    }
                }
            }

            onClicked: pageStack.push(Qt.resolvedUrl("ProfilePage.qml"), {
                                          "display_name": model.account_display_name,
                                          "username": model.account_acct,
                                          "user_id": model.account_id,
                                          "profileImage": model.account_avatar,
                                          "profileBackground": model.account_header,
                                          "note": model.account_note,
                                          "url": model.account_url,
                                          "followers_count": model.account_followers_count,
                                          "following_count": model.account_following_count,
                                          "statuses_count": model.account_statuses_count,
                                          "locked": model.account_locked,
                                          "bot": model.account_bot,
                                          "group": model.account_group
                                      })
        }

        ViewPlaceholder {
            enabled: memberList.count === 0 && !listMembersPage.loading
            text: listMembersPage.loadFailed ? qsTr("Could not load members") : qsTr("No members")
            hintText: listMembersPage.loadFailed ? "" : qsTr("This list has no accounts yet")
        }

        BusyIndicator {
            size: BusyIndicatorSize.Large
            anchors.centerIn: parent
            running: listMembersPage.loading && memberList.count === 0
        }

        VerticalScrollDecorator {}
    }

    WorkerScript {
        id: memberWorker
        source: "../lib/Worker.js"
        onMessage: {
            // Accounts added on the server: show them, and update the Lists page
            if (messageObject.mode === "addListMembers") {
                listMembersPage.membersChanged(listMembersPage.listId, messageObject.count)
                listMembersPage.reload()
                return
            }
            // An account removed from the list on the server: remove it here too
            if (messageObject.method === "DELETE") {
                var match = messageObject.action ? messageObject.action.match(/account_ids%5B%5D=(.+)$/) : null
                if (messageObject.success && match) {
                    for (var i = memberModel.count - 1; i >= 0; i--) {
                        if (String(memberModel.get(i).account_id) === match[1]) {
                            memberModel.remove(i)
                            listMembersPage.membersChanged(listMembersPage.listId, -1)
                            break
                        }
                    }
                }
                return
            }
            if (messageObject.mode !== "listMemberAccounts") return
            loadTimeout.stop()
            listMembersPage.loading = false
            listMembersPage.loadFailed = !messageObject.success
        }
    }

    // Add the accounts chosen on the search page to this list
    function addMembers(accountIds) {
        if (!accountIds || accountIds.length === 0) return
        memberWorker.sendMessage({
                                     "conf": Logic.conf,
                                     "method": "POST",
                                     "mode": "addListMembers",
                                     "count": accountIds.length,
                                     "params": { "account_ids": accountIds },
                                     "action": "lists/" + listId + "/accounts"
                                 })
    }

    function reload() {
        if (loading) return
        loading = true
        loadTimeout.restart()
        memberWorker.sendMessage({
                                     "action": "lists/" + listId + "/accounts",
                                     "method": "GET",
                                     "mode": "listMemberAccounts",
                                     "model": memberModel,
                                     // limit=0 gives all accounts in the list without paging
                                     "params": [{ "name": "limit", "data": 0 }],
                                     "conf": Logic.conf
                                 })
    }

    // The worker sends no answer when no account is logged in
    Timer {
        id: loadTimeout
        interval: 30 * 1000
        onTriggered: listMembersPage.loading = false
    }

    Component.onCompleted: reload()
}
