import QtQuick 2.2
import Sailfish.Silica 1.0
import "../../lib/API.js" as Logic
import "."


SilicaListView {
    id: myList

    quickScroll: appWindow.quickScrollEnabled

    property bool debug: false
    property string type
    // REFACTOR this is an issue that stems from mixing search in with List views
    // using list type should also help
    // Tag search mode: set on the search result views (#tag and word
    // searches both render a tag timeline). Exposes "Follow #tag" and
    // hides the "New Toot" / "Open in Browser" menu items.
    property bool isTagSearch: false
    // Whether the current account follows the tag shown by this timeline
    property bool tagFollowing: false
    // The tag name shown by this timeline, or "" for non-tag timelines
    property string currentTag: {
        if (type.indexOf("timelines/tag/") !== 0) return ""
        var name = type.substring("timelines/tag/".length).split("?")[0]
        try {
            return decodeURIComponent(name)
        } catch (e) {
            return name
        }
    }
    property string title
    property string description
    // Profile timelines: show "Add user to list" for an account the user follows
    property bool canAddToList: false
    property string listAccountId: ""
    property string listAccountName: ""
    property ListModel mdl: []
    property variant params: []
    property var notificationIds: []
    property var locale: Qt.locale()
    property bool autoLoadMore: true
    property bool loadStarted: false
    property int scrollOffset
    property string action: ""
    // should consider better names or
    // using min_ & max_id
    property string linkprev: ""
    property string linknext: ""
    property variant vars
    property variant conf
    property bool notifier: false
    property bool deduping: false
    property bool reachedEnd: false  // Flag to stop loading when timeline ends

    model:  mdl

    signal notify (string what, int num)
    onNotify: {
        if(debug) console.log(what + " - " + num)
    }
    signal openDrawer (bool setDrawer)
    onOpenDrawer: {
        //console.log("Open drawer: " + setDrawer)
    }
    signal send (string notice)
    onSend: {
        if (debug) console.log("LIST send signal emitted with notice: " + notice)
    }

    function checkNotifications(){
        console.log("checkNotifications")
        var notificationsNum = 0
        var notificationLastID = Logic.conf.notificationLastID;
        //Logic.conf.notificationLastID = 0;
        for(var i = 0; i < Logic.modelTLnotifications.count; i++) {
            if (notificationLastID < Logic.modelTLnotifications.get(i).id) {
                notificationLastID = Logic.modelTLnotifications.get(i).id
            }

            if (Logic.conf.notificationLastID < Logic.modelTLnotifications.get(i).id) {
                notificationsNum++
                Logic.notifier(Logic.modelTLnotifications.get(i))
            }
        }
        notificationsLbl.text = notificationsNum;
        Logic.conf.notificationLastID = notificationLastID;
    }
    header: PageHeader {
        title: myList.title
        description: myList.description
    }

    BusyLabel {
        id: myListBusyLabel
        running: model.count === 0 && timeoutTimer.running && !remove.running
        anchors {
            horizontalCenter: parent.horizontalCenter
            verticalCenter: parent.verticalCenter
        }

        Timer {
            id: timeoutTimer
            interval: 5000
            running: true
        }
    }

    ViewPlaceholder {
        id: loadStatusPlaceholder
        enabled: model.count === 0 && !myListBusyLabel.running && !remove.running
        text: qsTr("Nothing found")
    }

    PullDownMenu {
        id: mainPulleyMenu
        MenuItem {
            text: qsTr("Settings")
            visible:  parent.id !== "profilePage"
            onClicked: {
                pageStack.push(Qt.resolvedUrl("../SettingsPage.qml"), {})
            }
        }
        MenuItem {
            text: qsTr("My Profile")
            // wrong
            visible:  parent.id !== "profilePage"
            onClicked: {
                var activeAccount = Logic.conf.accounts && Logic.conf.accounts[Logic.conf.activeAccount]
                if (activeAccount && activeAccount.userInfo) {
                    var user = activeAccount.userInfo
                    pageStack.push(Qt.resolvedUrl("../ProfilePage.qml"), {
                        "display_name": user.account_display_name,
                        "username": user.account_acct || user.account_username,
                        "user_id": user.account_id,
                        "profileImage": user.account_avatar,
                        "profileBackground": user.account_header,
                        "note": user.account_note,
                        "url": user.account_url,
                        "followers_count": user.account_followers_count,
                        "following_count": user.account_following_count,
                        "statuses_count": user.account_statuses_count,
                        "locked": user.account_locked,
                        "bot": user.account_bot,
                        "group": user.account_group
                    })
                }
            }
        }
        MenuItem {
            text: qsTr("New Toot")
            // wrong for the first part
            visible:  parent.id !== "profilePage" && !myList.isTagSearch
            onClicked: {
                pageStack.push(Qt.resolvedUrl("../ConversationPage.qml"), {
                                   headerTitle: qsTr("New Toot"),
                                   type: "new"
                               })
            }
        }
/*
 * only makes sense on conversation page
        MenuItem {
            text: qsTr("Open in Browser")
            visible: typeof mainPage === 'undefined' && !myList.isTagSearch
            onClicked: {
                Qt.openUrlExternally(url)
            }
        }
*/
        MenuItem {
            text: qsTr("Add user to list")
            visible: myList.canAddToList
            onClicked: {
                pageStack.push(Qt.resolvedUrl("../AddToListsPage.qml"), {
                                   "accountId": myList.listAccountId,
                                   "accountName": myList.listAccountName
                               })
            }
        }

        MenuItem {
            text: qsTr("Reload")
            onClicked: {
                loadData("prepend")
            }
        }

        // Follow / unfollow the tag shown by this search result timeline
        MenuItem {
            text: myList.tagFollowing
                  ? qsTr("Unfollow #%1").arg(myList.currentTag)
                  : qsTr("Follow #%1").arg(myList.currentTag)
            visible: myList.isTagSearch && myList.currentTag.length > 0
            onClicked: {
                if (debug) console.log((myList.tagFollowing ? "Unfollow " : "Follow ") + "#" + myList.currentTag)
                worker.sendMessage({
                    "conf": Logic.conf,
                    "method": "POST",
                    "params": [],
                    "action": "tags/" + encodeURIComponent(myList.currentTag)
                             + (myList.tagFollowing ? "/unfollow" : "/follow")
                })
            }
        }
    }

    delegate: VisualContainer {}

    add: Transition {
        NumberAnimation { property: "opacity"; from: 0; to: 1.0; duration: 800 }
        NumberAnimation { property: "x"; duration: 800; easing.type: Easing.InOutBack }
    }

    remove: Transition {
        NumberAnimation { properties: "x,y"; duration: 800; easing.type: Easing.InOutBack }
    }

    onCountChanged: {
        if (debug) console.log("count changed on: " + title)
        //deDouble()
        //loadStarted = false

        /*contentY = scrollOffset
        if (debug) console.log("CountChanged!")*/
        if (count === 0) {
            loadData("prepend")
            timeoutTimer.start()
        }
    }

    footer: Item {
        id: footerItem
        visible: autoLoadMore
        width: parent.width
        height: Theme.itemSizeLarge
        Button {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.margins: Theme.paddingSmall
            anchors.bottomMargin: Theme.paddingLarge
            visible: false
            onClicked: {
                if (debug) console.log("autoLoadmore")
                //if (!loadStarted && !deduping)
                    loadData("append")
            }
        }

        BusyIndicator {
            running: loadStarted
            visible: myListBusyLabel.running ? false : true
            size: BusyIndicatorSize.Small
            anchors {
                verticalCenter: parent.verticalCenter
                horizontalCenter: parent.horizontalCenter
            }
        }
    }

    onContentYChanged: {
        if (Math.abs(contentY - scrollOffset) > Theme.itemSizeMedium) {
            openDrawer(contentY - scrollOffset  > 0 ? false : true )
            scrollOffset = contentY
        }
        // handled by footeritem
        if (footerItem && contentY + height > footerItem.y && !deduping && !loadStarted && autoLoadMore) {
                loadStarted = true
                if (debug) console.log("Loading more: " + title + " (append)")
                loadData("append")
        }
    }

    VerticalScrollDecorator {}

    WorkerScript {
        id: worker
        source: "../../lib/Worker.js"
        onMessage: {
            // Hashtag follow / unfollow result
            if (messageObject.action && messageObject.action.match(/^tags\/.+\/(un)?follow$/)) {
                if (messageObject.success) {
                    tagFollowing = messageObject.followed === true
                    if (debug) console.log("#" + currentTag + (tagFollowing ? " followed" : " unfollowed"))
                    // Refresh the "Hashtags" tab so the change shows up directly
                    if (tagFollowing && typeof tlHashtags !== "undefined")
                        tlHashtags.reload()
                }
                return
            }
            //  single tag
            if (messageObject.action && messageObject.action.match(/^tags\/[^\/]+$/) && messageObject.success) {
                tagFollowing = messageObject.following === true
                if (debug) console.log("#" + currentTag + " following=" + tagFollowing)
                return
            }

            if (messageObject.error){
                if (debug) console.log(JSON.stringify(messageObject))
            } else {
                if (debug) console.log(JSON.stringify(messageObject))
                // loadStarted = false
            }

            if (messageObject.fireNotification && notifier){
                //To-do a conditional to make sure not to fire old notifications
                //if ()
                //checkNotifications()
                if(debug) {
                    console.log("lastNo" + Logic.conf.notificationLastID)
                    console.log("thisNo" + messageObject.data.id)
                }

                if (Logic.conf['notify'] &&  messageObject.data.id > Logic.conf.notificationLastID) {
                    Logic.notifier(messageObject.data)
                    Logic.conf.notificationLastID = messageObject.data.id
                }
            }

            // temporary debugging measure
            if (messageObject.updatedAll){
                if (debug) console.log(title + ": Got all, count=" + model.count + ", itemsCount=" + messageObject.itemsCount + ", resetting loadStarted")
                if (model.count > 20) deDouble()
                loadStarted = false

                // Detect end of timeline: API returned 0 items in append mode
                if (messageObject.mode === "append" && messageObject.itemsCount === 0) {
                    if (debug) console.log(title + ": Reached end of timeline")
                    reachedEnd = true
                }
                // Reset reachedEnd on successful prepend (user refreshed)
                if (messageObject.mode === "prepend" && messageObject.itemsCount > 0) {
                    reachedEnd = false
                }
            }

            // the api  is stupid
            if (messageObject.LinkHeader) {
                // <https://mastodon.gamedev.place/api/v1/bookmarks?max_id=11041>; rel=\"next\",
                // <https://mastodon.gamedev.place/api/v1/bookmarks?min_id=14158>; rel=\"prev\""
                if (debug) console.log(messageObject.LinkHeader)

                var matches = /max_id=([0-9]+)/.exec(messageObject.LinkHeader);
                var maxlink = matches[0].split("=")[1];
                matches = /min_id=([0-9]+)/.exec(messageObject.LinkHeader);
                var minlink = matches[0].split("=")[1];
                if (debug) console.log("maxlink: " + maxlink)
                if (debug) console.log("minlink: " + minlink)
                linkprev = maxlink
                linknext = minlink
            }
        }
    }

    // Fetch the follow state of the tag when a tag search view is set up,
    // so the pull-down menu can offer Follow or Unfollow
    onTypeChanged: {
        if (isTagSearch && currentTag.length > 0) {
            if (debug) console.log("Querying follow state of #" + currentTag)
            worker.sendMessage({
                "conf": Logic.conf,
                "method": "GET",
                "params": [],
                "action": "tags/" + encodeURIComponent(currentTag)
            })
        }
    }

    Timer {
        id: initialLoadTimer
        interval: 200
        onTriggered: loadData("prepend")
    }

    Component.onCompleted: {
        initialLoadTimer.start()
        if (debug) console.log("MyList completed: " + title)
        // for setting focus on external ID from dbus
        // TO-DO I believe this is deprecated!
        if (externalId.length > 1 && title === "Notifications") {
            for(var i = 0; i < Logic.modelTLnotifications.count; i++) {
                if  ( Logic.modelTLnotifications.get(i).id === externalId)  {
                    myList.currentIndex = i
                    myList.positionViewAtEnd()
                    myList.positionViewAtIndex(i, ListView.Beginning)

                }
            }
        }
    }

    Timer {
        triggeredOnStart: false;
        interval: {

            /*
            * Varied calls so that server isn't hit
            * simultaenously ... this is hamfisted
            */
            var listInterval = Math.floor(Math.random() * 60)*10*1000
            if( title === "Home" ) listInterval = 10*60*1000
            if( title === "Local" ) listInterval = 20*60*1000
            if( title === "Federated" ) listInterval = 30*60*1000
            if( title === "Bookmarks" ) listInterval = 40*60*1000
            if( title === "Notifications" ) listInterval = 12*60*1000

            if(debug) console.log(title + ' interval: ' + listInterval)

            return listInterval
            }
        running: true;
        repeat: true
        onTriggered: {
            if(debug) console.log(title + ' ' + Date().toString())
            // let's avoid pre and appending at the same time!
            if ( ! loadStarted && ! deduping ) loadData("prepend")
        }
    }

    /*
    * Deduplication utility - O(n) implementation using hash lookup
    * Called on updates to model to remove duplicates
    */
    function deDouble(){
        deduping = true

        try {
            if (debug) console.log("deDouble: model count = " + model.count)

            var seen = {}
            var toRemove = []

            // Single pass: find duplicates using hash for O(1) lookup
            for (var i = 0; i < model.count; i++) {
                var id = model.get(i).id
                if (seen[id]) {
                    toRemove.push(i)
                    if (debug) console.log("Duplicate found at index " + i + ": " + id)
                } else {
                    seen[id] = true
                }
            }

            // Remove duplicates in reverse order to preserve indices
            for (var j = toRemove.length - 1; j >= 0; j--) {
                model.remove(toRemove[j], 1)
            }

            if (debug && toRemove.length > 0) {
                if (debug) console.log("Removed " + toRemove.length + " duplicates")
            }
        } catch (e) {
            if (debug) console.log("deDouble error: " + e)
        }

        deduping = false
    }

    /* Principle load function, uses websocket's worker.js
    *
    */

    function loadData(mode) {

        if (debug) console.log('loadData called: ' + mode + " in " + title)
        // Collect current model IDs using object for O(1) operations
        // This replaces the old approach that kept growing an array and deduping
        var idsSet = {}
        var i
        for(i = 0 ; i < model.count ; i++) {
            idsSet[model.get(i).id] = true
        }
        // Convert to array only when needed for passing to worker
        var currentIds = Object.keys(idsSet)

        var p = []
        if (params.length) {
            for(i = 0; i<params.length; i++)
                p.push(params[i])
        }

        /*
        * for some types, min_id, max_id
        * is obtained from link header
        */

        if (mode === "append" && model.count) {
            if ( linkprev === "" ) {
                p.push({name: 'max_id', data: model.get(model.count-1).id})
            } else {
                p.push({name: 'max_id', data: linkprev})
            }
        }
        if (mode === "prepend" && model.count) {
            if ( linknext === "" ) {
                p.push({name:'since_id', data: model.get(0).id})
            } else {
                p.push({name: 'since_id', data: linknext})
            }
            //p.push({name:'since_id', data: model.get(0).id})
        }

        // to keep the number of params the same for all requests
        // always set local

        if(title === "Local") {
            type = "timelines/public"
            p.push({name:'local', data: "true"})
        } else {
            p.push({name:'local', data: "false"})
        }

        // we push the ids via params which we remove in the WorkerScript
        if (model.count) {
            p.push({name:'ids', data: currentIds})
        }

        var msg = {
            'action'    : type,
            'params'    : p,
            'model'     : model,
            'mode'      : mode,
            'conf'      : Logic.conf
        }

        //if (debug) console.log(JSON.stringify(msg))
        if (type !== "")
            worker.sendMessage(msg)
    }
}

