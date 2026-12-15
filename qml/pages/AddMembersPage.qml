import QtQuick 2.2
import Sailfish.Silica 1.0
import "../lib/API.js" as Logic

// Find accounts the user follows, by name or username, and tick the ones to
// add to a list. Mastodon searches only followed accounts here
// (accounts/search with following=true), since only those can be in a list.
// The ticked accounts are added when the page is left (see accountsChosen).
Page {
    id: addMembersPage

    property string listTitle: ""
    // Accounts already in the list: shown ticked, and cannot be ticked again
    property var memberIds: []
    // account id -> true for the accounts ticked on this page
    property var chosen: ({})
    property int chosenCount: 0
    property bool searching: false
    property string lastQuery: ""
    property bool sent: false

    // Sent once, when the page is left, with the ids of the ticked accounts
    signal accountsChosen(var accountIds)

    allowedOrientations: Orientation.All

    function isMember(accountId) {
        return memberIds.indexOf(String(accountId)) !== -1
    }

    function toggle(accountId) {
        var c = {}
        for (var k in chosen) c[k] = chosen[k]
        if (c[accountId]) delete c[accountId]
        else c[accountId] = true
        chosen = c
        chosenCount = Object.keys(c).length
    }

    function search(query) {
        query = query.trim()
        if (query === lastQuery) return
        lastQuery = query
        // A new model for each search, so a late answer to an older search
        // cannot mix into the results of this one
        resultView.model = Qt.createQmlObject('import QtQuick 2.0; ListModel {}', addMembersPage)
        if (query.length === 0) {
            searching = false
            return
        }
        searching = true
        searchWorker.sendMessage({
                                     "action": "accounts/search",
                                     "method": "GET",
                                     "mode": "append",
                                     "model": resultView.model,
                                     "params": [{ "name": "q", "data": encodeURIComponent(query) },
                                                { "name": "following", "data": "true" },
                                                { "name": "resolve", "data": "false" },
                                                { "name": "limit", "data": 40 }],
                                     "conf": Logic.conf
                                 })
    }

    onStatusChanged: {
        if (status === PageStatus.Deactivating && !sent) {
            sent = true
            accountsChosen(Object.keys(chosen))
        }
    }

    SilicaListView {
        id: resultView
        anchors.fill: parent
        model: ListModel {}

        header: Column {
            width: resultView.width

            PageHeader {
                title: qsTr("Add user to list")
                description: addMembersPage.listTitle
            }

            // Twice the room between the list name in the header and the help text
            Item {
                width: parent.width
                height: Theme.paddingLarge
            }

            // Help text above the search field, in the system's text size
            Label {
                x: Theme.horizontalPageMargin
                width: parent.width - 2 * Theme.horizontalPageMargin
                text: qsTr("Search for accounts you already follow by name or username")
                wrapMode: Text.Wrap
                color: Theme.secondaryHighlightColor
            }

            SearchField {
                id: searchField
                width: parent.width
                placeholderText: qsTr("Name or username")
                inputMethodHints: Qt.ImhNoAutoUppercase
                EnterKey.iconSource: "image://theme/icon-m-enter-close"
                EnterKey.onClicked: {
                    searchTimer.stop()
                    addMembersPage.search(text)
                    focus = false
                }
                onTextChanged: searchTimer.restart()
                Component.onCompleted: forceActiveFocus()

                // Search while typing, after a short pause
                Timer {
                    id: searchTimer
                    interval: 500
                    onTriggered: addMembersPage.search(searchField.text)
                }
            }

            Label {
                visible: addMembersPage.chosenCount > 0
                x: Theme.horizontalPageMargin
                width: parent.width - 2 * Theme.horizontalPageMargin
                text: qsTr("%n user(s) will be added when you leave this page", "", addMembersPage.chosenCount)
                wrapMode: Text.Wrap
                font.pixelSize: Theme.fontSizeExtraSmall
                color: Theme.highlightColor
            }

            Item {
                width: parent.width
                height: Theme.paddingMedium
            }
        }

        delegate: ListItem {
            id: delegate

            property bool member: addMembersPage.isMember(model.account_id)
            property bool ticked: member || addMembersPage.chosen[String(model.account_id)] === true

            width: resultView.width
            contentHeight: Math.max(avatar.height, info.height) + Theme.paddingMedium * 2
            enabled: !member
            onClicked: addMembersPage.toggle(String(model.account_id))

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

                Icon {
                    visible: avatar.status !== Image.Ready
                    source: "image://theme/icon-m-person"
                    anchors.centerIn: parent
                }
            }

            Column {
                id: info
                anchors {
                    left: avatar.right
                    leftMargin: Theme.paddingLarge
                    right: tick.left
                    rightMargin: Theme.paddingMedium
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
                    text: delegate.member ? qsTr("Already in the list") : "@" + model.account_acct
                    color: delegate.highlighted ? Theme.secondaryHighlightColor : Theme.secondaryColor
                    font.pixelSize: Theme.fontSizeExtraSmall
                    truncationMode: TruncationMode.Fade
                }
            }

            // Ticked: will be added (or is already in the list)
            Switch {
                id: tick
                checked: delegate.ticked
                automaticCheck: false
                enabled: !delegate.member
                onClicked: addMembersPage.toggle(String(model.account_id))
                anchors {
                    right: parent.right
                    rightMargin: Theme.horizontalPageMargin - Theme.paddingLarge
                    verticalCenter: parent.verticalCenter
                }
            }
        }

        ViewPlaceholder {
            enabled: resultView.count === 0 && addMembersPage.lastQuery !== "" && !addMembersPage.searching
            text: qsTr("No followed users found")
            hintText: qsTr("Only users you follow can be added to a list")
        }

        BusyIndicator {
            size: BusyIndicatorSize.Medium
            anchors.centerIn: parent
            running: addMembersPage.searching && resultView.count === 0
        }

        VerticalScrollDecorator {}
    }

    WorkerScript {
        id: searchWorker
        source: "../lib/Worker.js"
        // Any answer ends the busy state; the results go straight into the model
        onMessage: addMembersPage.searching = false
    }

    // No answer comes when the network fails or no account is logged in
    Timer {
        running: addMembersPage.searching
        interval: 15 * 1000
        onTriggered: addMembersPage.searching = false
    }
}
