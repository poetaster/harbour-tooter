import QtQuick 2.2
import Sailfish.Silica 1.0
import "../lib/API.js" as Logic

// Choose which of the user's lists an account is in. The lists the account
// is already in are switched on. Changes are saved when the page is left:
// the account is added to the lists switched on and removed from the lists
// switched off. Mastodon only lets you add accounts you follow.
Page {
    id: addToListsPage

    property string accountId: ""
    property string accountName: ""

    property bool listsLoaded: false
    property bool memberLoaded: false
    property bool loadFailed: false
    property bool saved: false
    // list id -> true, as on the server and as chosen on this page
    property var original: ({})
    property var chosen: ({})

    allowedOrientations: Orientation.All

    function setChosen(listId, on) {
        var c = {}
        for (var k in chosen) c[k] = chosen[k]
        c[listId] = on
        chosen = c
    }

    // Send the changes in the background, so they finish after the page is gone
    function save() {
        if (saved || !listsLoaded || !memberLoaded) return
        saved = true
        for (var i = 0; i < listModel.count; i++) {
            var listId = listModel.get(i).list_id
            var was = original[listId] === true
            var now = chosen[listId] === true
            if (now && !was) {
                appWindow.sendInBackground({
                                               "conf": Logic.conf,
                                               "method": "POST",
                                               "bgAction": true,
                                               "params": { "account_ids": [accountId] },
                                               "action": "lists/" + listId + "/accounts"
                                           })
            } else if (was && !now) {
                appWindow.sendInBackground({
                                               "conf": Logic.conf,
                                               "method": "DELETE",
                                               "params": [],
                                               "action": "lists/" + listId + "/accounts?account_ids%5B%5D=" + accountId
                                           })
            }
        }
    }

    onStatusChanged: {
        if (status === PageStatus.Deactivating)
            save()
    }

    SilicaListView {
        id: listView
        anchors.fill: parent
        model: ListModel { id: listModel }

        header: PageHeader {
            title: qsTr("Add user to list")
            description: addToListsPage.accountName
        }

        // The list's name on the left, its switch on the right
        delegate: ListItem {
            id: delegate

            property var parts: Logic.splitLeadingEmoji(model.list_title)
            property bool on: addToListsPage.chosen[model.list_id] === true

            width: listView.width
            enabled: addToListsPage.memberLoaded
            onClicked: addToListsPage.setChosen(model.list_id, !on)

            Label {
                text: delegate.parts.emoji !== "" ? delegate.parts.emoji + "  " + delegate.parts.text : delegate.parts.text
                color: delegate.highlighted ? Theme.highlightColor : Theme.primaryColor
                truncationMode: TruncationMode.Fade
                anchors {
                    left: parent.left
                    leftMargin: Theme.horizontalPageMargin
                    right: listSwitch.left
                    rightMargin: Theme.paddingMedium
                    verticalCenter: parent.verticalCenter
                }
            }

            Switch {
                id: listSwitch
                checked: delegate.on
                automaticCheck: false
                enabled: addToListsPage.memberLoaded
                onClicked: addToListsPage.setChosen(model.list_id, !delegate.on)
                anchors {
                    right: parent.right
                    rightMargin: Theme.horizontalPageMargin - Theme.paddingLarge
                    verticalCenter: parent.verticalCenter
                }
            }
        }

        ViewPlaceholder {
            enabled: listView.count === 0 && (addToListsPage.listsLoaded || addToListsPage.loadFailed)
            text: addToListsPage.loadFailed ? qsTr("Could not load lists") : qsTr("No lists")
            hintText: addToListsPage.loadFailed ? "" : qsTr("Lists you make on Mastodon are shown here")
        }

        BusyIndicator {
            size: BusyIndicatorSize.Large
            anchors.centerIn: parent
            running: !addToListsPage.loadFailed && (!addToListsPage.listsLoaded || !addToListsPage.memberLoaded)
        }

        VerticalScrollDecorator {}
    }

    WorkerScript {
        id: listWorker
        source: "../lib/Worker.js"
        onMessage: {
            if (messageObject.action === "lists" && messageObject.mode === "followedLists") {
                addToListsPage.listsLoaded = messageObject.success
                if (!messageObject.success) addToListsPage.loadFailed = true
            } else if (messageObject.mode === "accountLists") {
                if (!messageObject.success) {
                    addToListsPage.loadFailed = true
                    return
                }
                var o = {}
                for (var i = 0; i < messageObject.listIds.length; i++)
                    o[messageObject.listIds[i]] = true
                addToListsPage.original = o
                var c = {}
                for (var k in o) c[k] = true
                addToListsPage.chosen = c
                addToListsPage.memberLoaded = true
            }
        }
    }

    Component.onCompleted: {
        listWorker.sendMessage({
                                   "action": "lists",
                                   "method": "GET",
                                   "mode": "followedLists",
                                   "skipCounts": true,
                                   "model": listModel,
                                   "params": [],
                                   "conf": Logic.conf
                               })
        listWorker.sendMessage({
                                   "action": "accounts/" + accountId + "/lists",
                                   "method": "GET",
                                   "mode": "accountLists",
                                   "params": [],
                                   "conf": Logic.conf
                               })
    }
}
