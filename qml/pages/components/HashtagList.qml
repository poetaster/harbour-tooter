import QtQuick 2.2
import Sailfish.Silica 1.0
import "../../lib/API.js" as Logic

// The hashtags the user follows (Mastodon 4.0+, GET /api/v1/followed_tags).
// Tapping a hashtag delegate opens its timeline.
// Press and hold the delegate to unfollow this hashtag

SilicaListView {
    id: hashtagList

    property string title: qsTr("Hashtags")
    property bool loading: false
    property bool loadFailed: false
    property double lastLoaded: 0

    signal openDrawer (bool setDrawer)

    model: ListModel { id: tagModel }

    header: PageHeader {
        title: hashtagList.title
    }

    PullDownMenu {
        MenuItem {
            text: qsTr("Reload")
            onClicked: hashtagList.reload()
        }
    }

    // Confirmation for unfollowing a hashtag
    RemorseItem {
        id: remorseUnfollow
    }

    delegate: ListItem {
        id: delegate

        width: parent.width
        contentHeight: tagInfo.height + Theme.paddingLarge * 2

        Column {
            id: tagInfo
            anchors {
                left: parent.left
                right: parent.right
                leftMargin: Theme.horizontalPageMargin
                rightMargin: Theme.horizontalPageMargin
                verticalCenter: parent.verticalCenter
            }

            Label {
                id: tagName
                width: parent.width
                text: "#" + model.tag_name
                color: delegate.highlighted ? Theme.highlightColor : Theme.primaryColor
                truncationMode: TruncationMode.Fade
            }

            Label {
                id: tagUses
                width: parent.width
                text: qsTr("%n post(s) in the past week", "", model.tag_uses)
                font.pixelSize: Theme.fontSizeExtraSmall
                color: delegate.highlighted ? Theme.secondaryHighlightColor : Theme.secondaryColor
                truncationMode: TruncationMode.Fade
            }
        }

        menu: ContextMenu {
            MenuItem {
                text: qsTr("Unfollow #%1").arg(model.tag_name)
                onClicked: {
                    remorseUnfollow.execute(delegate,
                            qsTr("Unfollow #%1").arg(model.tag_name),
                            function() {
                                tagWorker.sendMessage({
                                    "conf": Logic.conf,
                                    "method": "POST",
                                    "params": [],
                                    "action": "tags/" + encodeURIComponent(model.tag_name) + "/unfollow"
                                })
                            })
                }
            }
        }

        onClicked: pageStack.push(Qt.resolvedUrl("../HashtagPage.qml"), { "tag": model.tag_name })
    }

    ViewPlaceholder {
        enabled: hashtagList.count === 0 && !hashtagList.loading
        text: hashtagList.loadFailed ? qsTr("Could not load hashtags") : qsTr("No followed hashtags")
        hintText: hashtagList.loadFailed
                  ? qsTr("Following hashtags needs Mastodon 4.0 or newer on your server")
                  : qsTr("Hashtags you follow on Mastodon are listed here")
    }

    BusyIndicator {
        size: BusyIndicatorSize.Large
        anchors.centerIn: parent
        running: hashtagList.loading && hashtagList.count === 0
    }

    VerticalScrollDecorator {}

    // Hide and show the navigation panel while scrolling, like the other timelines
    property real scrollOffset: 0
    onContentYChanged: {
        if (Math.abs(contentY - scrollOffset) > Theme.itemSizeMedium) {
            openDrawer(contentY - scrollOffset > 0 ? false : true)
            scrollOffset = contentY
        }
    }

    WorkerScript {
        id: tagWorker
        source: "../../lib/Worker.js"
        onMessage: {
            // Unfollow result: remove the tag from the list when confirmed
            if (messageObject.action && messageObject.action.match(/^tags\/.+\/unfollow$/)) {
                if (messageObject.success && messageObject.followed === false) {
                    var tag
                    try {
                        tag = decodeURIComponent(messageObject.tag)
                    } catch (e) {
                        tag = messageObject.tag
                    }
                    for (var i = tagModel.count - 1; i >= 0; i--) {
                        if (tagModel.get(i).tag_name === tag) {
                            tagModel.remove(i)
                            break
                        }
                    }
                    // Re-fetch the list next time the page is shown
                    lastLoaded = 0
                }
                return
            }
            if (messageObject.action !== "followed_tags") return
            loadTimeout.stop()
            hashtagList.loading = false
            hashtagList.loadFailed = !messageObject.success
            if (messageObject.success)
                hashtagList.lastLoaded = Date.now()
        }
    }

    function reload() {
        if (loading) return
        loading = true
        loadTimeout.restart()
        tagWorker.sendMessage({
                                  "action": "followed_tags",
                                  "method": "GET",
                                  "mode": "replace",
                                  "model": tagModel,
                                  "params": [{ "name": "limit", "data": 200 }],
                                  "conf": Logic.conf
                              })
    }

    // Called when the page is shown: follows made elsewhere show up,
    // without asking the server more than once a minute
    // TO-DO, refactor the timers, preferably right out.
    function reloadIfStale() {
        if (Date.now() - lastLoaded > 60 * 1000)
            reload()
    }

    // The worker sends no answer when no account is logged in
    Timer {
        id: loadTimeout
        interval: 30 * 1000
        onTriggered: hashtagList.loading = false
    }

    Timer {
        id: initialLoadTimer
        interval: 300
        running: true
        onTriggered: hashtagList.reload()
    }
}
