import QtQuick 2.2
import Sailfish.Silica 1.0
import "../../lib/API.js" as Logic

// The user's lists (GET /api/v1/lists), with the number of accounts in each.
// Mastodon lists have no icon of their own, so an emoji at the start of the
// title is shown as the list's icon. Tapping a list opens its timeline.
SilicaListView {
    id: listsList

    property string title: qsTr("Lists")
    property bool loading: false
    property bool loadFailed: false
    property double lastLoaded: 0

    // creating a list
    property string createError: ""
    property bool creating: false

    signal openDrawer (bool setDrawer)

    model: ListModel { id: listModel }

    header: PageHeader {
        title: listsList.title
    }

    PullDownMenu {
        MenuItem {
            text: qsTr("Reload")
            onClicked: listsList.reload()
        }
        MenuItem {
            text: qsTr("Create list")
            onClicked: listsList.toggleCreate()
        }
    }

    // Confirmation for deleting a list
    RemorseItem {
        id: remorseRemoveList
    }

    delegate: ListItem {
        id: delegate

        property var parts: Logic.splitLeadingEmoji(model.list_title)

        width: parent.width
        contentHeight: Math.max(listIcon.height, listInfo.height) + Theme.paddingLarge * 2

        // The list's emoji, or a people icon when the title has none
        Item {
            id: listIcon
            width: Theme.iconSizeMedium
            height: Theme.iconSizeMedium
            anchors {
                left: parent.left
                leftMargin: Theme.horizontalPageMargin
                verticalCenter: parent.verticalCenter
            }

            Label {
                visible: delegate.parts.emoji !== ""
                text: delegate.parts.emoji
                font.pixelSize: Theme.fontSizeExtraLarge
                anchors.centerIn: parent
            }

            Icon {
                visible: delegate.parts.emoji === ""
                source: "image://theme/icon-m-people"
                highlighted: delegate.highlighted
                anchors.centerIn: parent
            }
        }

        Column {
            id: listInfo
            anchors {
                left: listIcon.right
                leftMargin: Theme.paddingLarge
                right: parent.right
                rightMargin: Theme.horizontalPageMargin
                verticalCenter: parent.verticalCenter
            }

            Label {
                width: parent.width
                text: delegate.parts.text
                color: delegate.highlighted ? Theme.highlightColor : Theme.primaryColor
                truncationMode: TruncationMode.Fade
            }

            Label {
                width: parent.width
                text: model.list_members < 0 ? " "
                                             : qsTr("%n user(s)", "", model.list_members)
                font.pixelSize: Theme.fontSizeExtraSmall
                color: delegate.highlighted ? Theme.secondaryHighlightColor : Theme.secondaryColor
                truncationMode: TruncationMode.Fade
            }
        }

        // Press and hold: edit (show the members) or delete the list
        menu: ContextMenu {
            MenuItem {
                text: qsTr("Edit list")
                onClicked: {
                    var page = pageStack.push(Qt.resolvedUrl("../ListMembersPage.qml"), {
                                                  "listId": model.list_id,
                                                  "listTitle": model.list_title
                                              })
                    page.membersChanged.connect(listsList.membersChanged)
                }
            }
            MenuItem {
                text: qsTr("Delete list")
                onClicked: {
                    var listId = model.list_id
                    remorseRemoveList.execute(delegate, qsTr("Deleting list"), function() {
                        listWorker.sendMessage({
                                                   "conf": Logic.conf,
                                                   "method": "DELETE",
                                                   "params": [],
                                                   "action": "lists/" + listId
                                               })
                    })
                }
            }
        }

        onClicked: pageStack.push(Qt.resolvedUrl("../ListPage.qml"), {
                                      "listId": model.list_id,
                                      "listTitle": model.list_title
                                  })
    }

    ViewPlaceholder {
        enabled: listsList.count === 0 && !listsList.loading
        text: listsList.loadFailed ? qsTr("Could not load lists") : qsTr("No lists")
        hintText: listsList.loadFailed ? "" : qsTr("Lists you make on Mastodon are shown here")
    }

    BusyIndicator {
        size: BusyIndicatorSize.Large
        anchors.centerIn: parent
        running: listsList.loading && listsList.count === 0
    }

    VerticalScrollDecorator {}

    // Create a list: input field at the bottom of the screen
        height: createColumn.height + Theme.paddingLarge * 2
   Column {
            id: createBar
            width: parent.width
            spacing: Theme.paddingMedium
            opacity: .5
            height: createRow.height + Theme.paddingLarge * 2
            anchors.bottom: parent.bottom

            Label {
                visible: createError !== ""
                width: parent.width
                leftPadding: Theme.horizontalPageMargin
                rightPadding: Theme.horizontalPageMargin
                text: createError
                wrapMode: Text.Wrap
                color: Theme.errorColor
            }

            Row {
                id: createRow
                width: parent.width
                spacing: Theme.paddingLarge

                TextField {
                    id: createField
                    width: parent.width
                    text: ""
                    placeholderText: qsTr("List title")
                    color: Theme.highlightColor
                    opacity: .8
                    EnterKey.enabled: true
                    EnterKey.highlighted: true
                    EnterKey.iconSource: "image://theme/icon-m-accept"
                    EnterKey.onClicked: listsList.submitCreate()
                }

                Button {
                    id: addBtn
                    text: qsTr("Add")
                    onClicked: listsList.submitCreate()
                }
/*
                Button {
                    id: closeBtn
                    text: ""
                    width: Theme.iconSizeLarge + Theme.paddingLarge * 2
                    icon.source: "image://theme/icon-m-close"
                    icon.width: Theme.iconSizeSmall
                    icon.height: Theme.iconSizeSmall
                    onClicked: listsList.closeCreate()
                }
 */
            }
    }

    // Hide and show the navigation panel while scrolling, like the other timelines
    property real scrollOffset: 0
    onContentYChanged: {
        if (Math.abs(contentY - scrollOffset) > Theme.itemSizeMedium) {
            openDrawer(contentY - scrollOffset > 0 ? false : true)
            scrollOffset = contentY
        }
    }

    WorkerScript {
        id: listWorker
        source: "../../lib/Worker.js"
        onMessage: {
            // A list was created: reload to show it
            if (messageObject.method === "POST" && messageObject.action === "lists") {
                creating = false
                createTimeout.stop()
                listsList.reload()
                return
            }
            // A list deleted on the server: remove it here too
            if (messageObject.method === "DELETE" && messageObject.action
                    && messageObject.action.indexOf("lists/") === 0) {
                if (messageObject.success) {
                    var deletedId = messageObject.action.substring(6)
                    for (var d = listModel.count - 1; d >= 0; d--) {
                        if (listModel.get(d).list_id === deletedId) {
                            listModel.remove(d)
                            break
                        }
                    }
                }
                return
            }
            if (messageObject.action !== "lists") return
            // The number of accounts in one list
            if (messageObject.mode === "listMembers") {
                for (var i = 0; i < listModel.count; i++) {
                    if (listModel.get(i).list_id === messageObject.listId) {
                        listModel.setProperty(i, "list_members", messageObject.count)
                        break
                    }
                }
                return
            }
            loadTimeout.stop()
            listsList.loading = false
            listsList.loadFailed = !messageObject.success
            if (messageObject.success)
                listsList.lastLoaded = Date.now()
        }
    }

    // Members were added or removed on the members page: update the count
    function membersChanged(listId, delta) {
        for (var i = 0; i < listModel.count; i++) {
            if (listModel.get(i).list_id === listId) {
                if (listModel.get(i).list_members >= 0)
                    listModel.setProperty(i, "list_members", Math.max(0, listModel.get(i).list_members + delta))
                break
            }
        }
    }

    function reload() {
        if (loading) return
        loading = true
        loadTimeout.restart()
        listWorker.sendMessage({
                                   "action": "lists",
                                   "method": "GET",
                                   "mode": "followedLists",
                                   "model": listModel,
                                   "params": [],
                                   "conf": Logic.conf
                               })
    }

    // Called when the page is shown: lists made or changed elsewhere show up,
    // without asking the server more than once a minute
    function reloadIfStale() {
        if (Date.now() - lastLoaded > 60 * 1000)
            reload()
    }

    // ---- Create a list ----

    function toggleCreate() {
        if (createBar.visible)
            closeCreate()
        else
            openCreate()
    }

    function openCreate() {
        createError = ""
        createField.text = ""
        createBar.visible = true
        createField.forceActiveFocus()
    }

    function closeCreate() {
        createBar.visible = false
    }

    // Title check: letters, digits, emojis, hyphens; spaces become hyphens;
    // fewer than 70 characters. Returns "" when invalid.
    function cleanTitle(raw) {
        var name = ""
        for (var i = 0; i < raw.length; i++) {
            var code = raw.charCodeAt(i)
            if (code === 0x20 || code === 0x09) name += "-"
            else if (code >= 0x80) name += raw.charAt(i)
            else if (code >= 0x30 && code <= 0x39
                     || (code >= 0x41 && code <= 0x5a)
                     || (code >= 0x61 && code <= 0x7a)
                     || code === 0x2d) name += raw.charAt(i)
            else return ""
        }
        if (name.length === 0 || name.length >= 70) return ""
        return name
    }

    function submitCreate() {
        var name = cleanTitle(createField.text)
        if (name === "") {
            createError = qsTr("Use letters, digits, emojis or spaces, fewer than 70 characters")
            return
        }
        createError = ""
        createBar.visible = false
        creating = true
        createTimeout.restart()
        listWorker.sendMessage({
                                   "conf": Logic.conf,
                                   "method": "POST",
                                   "params": { "title": name },
                                   "action": "lists"
                               })
    }

    // The worker sends no answer when no account is logged in
    Timer {
        id: loadTimeout
        interval: 30 * 1000
        onTriggered: listsList.loading = false
    }

    // The worker only answers when the request succeeded (API.post reports
    // success only): assume it failed when nothing arrives in time
    Timer {
        id: createTimeout
        interval: 15 * 1000
        onTriggered: {
            creating = false
            createBar.visible = true
            createError = qsTr("Could not create the list. Check the connection and try again.")
        }
    }

    Timer {
        id: initialLoadTimer
        interval: 400
        running: true
        onTriggered: listsList.reload()
    }
}
