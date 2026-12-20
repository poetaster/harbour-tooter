import QtQuick 2.2
import QtQml.Models 2.1
import Sailfish.Silica 1.0
import Nemo.DBus 2.0

import "../lib/API.js" as Logic
import "./components/"


Page {
    id: mainPage
    property bool debug: false
    property bool isFirstPage: true
    property bool isTablet: true //Screen.sizeCategory >= Screen.Large
    // for people search
    property string suggestedUser: ""
    property ListModel suggestedModel
    // incoming from dbus openUrl
    property string externalId:""
    property bool quickAccountSwitchHintActive: !Logic.conf.multipleAccountsHintCompleted && Logic.conf.accounts.length > 1
    
    allowedOrientations: Orientation.All


/*
    DBusAdaptor {
        id: dbus
        bus: DBus.SessionBus
        service: 'de.poetaster.tooterb'
        iface: 'de.poetaster.tooterb'
        path: '/de/poetaster/tooterb'
        xml: '<interface name="de.poetaster.tooterb">
               <method name="openUrl">
                 <arg name="url" type="s" direction="in">
                   <doc:doc><doc:summary>url to open</doc:summary></doc:doc>
                 </arg>
               </method>
               <method name="Open">
                 <arg name="url" type="s" direction="in">
                   <doc:doc><doc:summary>url to open</doc:summary></doc:doc>
                 </arg>
               </method>
             </interface>'

        function openUrl(u) {
            console.log("openUrl called via DBus:" + u)
            // Use the URL parser to detect Mastodon resource types
            var url = u.toString()
            var username
            var searchUrl
            if (url.indexOf("?uri") !== -1) {
                url = url.split("?")[1]
                url = url.split("=")[1]
                searchUrl = Logic.seqDecode(url)
            }
            var parsed = Logic.parseMastodonUrl(searchUrl)
            username = parsed.username

            // For recognized Mastodon URLs (tag, profile, status), delegate to MainPage
            if (parsed.type === "status"){
                resolveStatusUrl(url,true)
                //loader.sourceComponent = loading
                //searchField.text = '@' + username
                //tlSearch.search = searchField.text
                // slideshow.positionViewAtIndex(7, ListView.SnapToItem)
            } else if (parsed.type !== "unknown") {
                pageStack.pop(pageStack.find(function(page) {
                    var check = page.isFirstPage === true
                    if (check)
                        page.onLinkActivated(u.toString())
                    return check
                }))
            }
        }
        function open(u) {
          openUrl(u)
        }
    }
*/
    onSuggestedUserChanged:  {
        //console.log(suggestedUser)
        suggestedModel = Qt.createQmlObject( 'import QtQuick 2.0; ListModel {   }', Qt.application, 'InternalQmlObject' )
        if (suggestedUser.length > 0) {
            var msg = {
                "action": 'accounts/search',
                "method": 'GET',
                "model": suggestedModel,
                "mode": "append",
                "params": [{
                        "name": "q",
                        "data": suggestedUser
                    }],
                "conf": Logic.conf
            }
            worker.sendMessage(msg)
        }
    }

    // Docked Navigation panel
    DockedPanel {
        id: infoPanel
        open: true
        width: isPortrait ? parent.width : Theme.itemSizeLarge
        height: isPortrait ? (Theme.itemSizeLarge + navigation.menuHeight) : parent.height
        dock: isPortrait ? Dock.Bottom : Dock.Right

        NavigationPanel {
            id: navigation
            isPortrait: mainPage.isPortrait
            dockedPanelMouseArea: parent
            onSlideshowShow: {
                if (debug) console.log(vIndex)

                slideshow.positionViewAtIndex(vIndex, ListView.SnapToItem)
            }
            onScrollToTop: {
                // Scroll the corresponding list to top
                var lists = [tlHome, tlNotifications, tlLocal, tlPublic, tlBookmarks, tlHashtags, tlLists, null, tlTrending]
                if (lists[vIndex]) {
                    lists[vIndex].positionViewAtBeginning()
                }
            }
        }
    }

    InteractionHintLabel {
        z: 1
        anchors.bottom: parent.bottom
        anchors.bottomMargin: infoPanel.visibleSize
        text: qsTr("Press and hold the home tab to switch account")
        opacity: navigation.showInteractionHintLabel && infoPanel.visible ? 1 : 0
        Behavior on opacity { FadeAnimator {} }
    }

    ObjectModel {
        id: visualModel

        MyList {
            id: tlHome
            title: qsTr("Home")
            type: "timelines/home"
            mdl: Logic.modelTLhome
            width: isPortrait ? slideshow.itemWidth : slideshow.itemWidth - Theme.itemSizeLarge
            height: slideshow.itemHeight
            onOpenDrawer: isPortrait ? infoPanel.open = setDrawer : infoPanel.open = true

            onCountChanged: if (count == 0) worker.verifyCredentials()
        }

        MyList {
            id: tlNotifications
            title: qsTr("Notifications")
            type: "notifications"
            notifier: true
            mdl: Logic.modelTLnotifications
            width: isPortrait ? slideshow.itemWidth : slideshow.itemWidth - Theme.itemSizeLarge
            height: slideshow.itemHeight
            onOpenDrawer: isPortrait ? infoPanel.open = setDrawer : infoPanel.open = true
        }

        MyList {
            id: tlLocal
            title: qsTr("Local")
            type: "timelines/public?local=true"
            //params: ["local", true]
            mdl: Logic.modelTLlocal
            width: isPortrait ? slideshow.itemWidth : slideshow.itemWidth - Theme.itemSizeLarge
            height: slideshow.itemHeight
            onOpenDrawer: isPortrait ? infoPanel.open = setDrawer : infoPanel.open = true
        }

        MyList {
            id: tlPublic
            title: qsTr("Federated")
            type: "timelines/public"
            mdl: Logic.modelTLpublic
            width: isPortrait ? slideshow.itemWidth : slideshow.itemWidth - Theme.itemSizeLarge
            height: slideshow.itemHeight
            onOpenDrawer: isPortrait ? infoPanel.open = setDrawer : infoPanel.open = true
        }

        MyList {
            id: tlBookmarks
            title: qsTr("Bookmarks")
            type: "bookmarks"
            mdl: Logic.modelTLbookmarks
            width: isPortrait ? slideshow.itemWidth : slideshow.itemWidth - Theme.itemSizeLarge
            height: slideshow.itemHeight
            onOpenDrawer: isPortrait ? infoPanel.open = setDrawer : infoPanel.open = true
        }

        HashtagList {
            id: tlHashtags
            width: isPortrait ? slideshow.itemWidth : slideshow.itemWidth - Theme.itemSizeLarge
            height: slideshow.itemHeight
            onOpenDrawer: isPortrait ? infoPanel.open = setDrawer : infoPanel.open = true
        }

        // The user's lists; tapping one opens its timeline
        ListsList {
            id: tlLists
            width: isPortrait ? slideshow.itemWidth : slideshow.itemWidth - Theme.itemSizeLarge
            height: slideshow.itemHeight
            onOpenDrawer: isPortrait ? infoPanel.open = setDrawer : infoPanel.open = true
        }

        Item {
            id: tlSearch

            property ListModel mdl: ListModel {}
            property string search

            width:  slideshow ? (isPortrait ? slideshow.itemWidth : slideshow.itemWidth - Theme.itemSizeLarge) : 0
            height: slideshow ? slideshow.itemHeight : 0
            onSearchChanged: {
                if (debug) console.log(search)
                loader.sourceComponent = loading
                if (search.charAt(0) === "@") {
                    suggestedUser = tlSearch.search.substring(1)
                    loader.sourceComponent = userListComponent
                } else if (search.charAt(0) === "#") {
                    loader.sourceComponent = tagListComponent
                } else loader.sourceComponent = wordListComponent
            }

            Loader {
                id: loader
                anchors.fill: parent
            }

            Column {
                id: headerContainer
                width: tlSearch.width
                PageHeader {
                    title: qsTr("Search")
                }

                SearchField {
                    id: searchField
                    width: parent.width
                    anchors {
                        bottomMargin: 100
                    }

                    placeholderText: qsTr("@user or #term")
                    text: tlSearch.search
                    EnterKey.iconSource: "image://theme/icon-m-enter-close"
                    //onTextChanged: {
                    EnterKey.onClicked: {
                        tlSearch.search = text.toLowerCase().trim()
                        focus = false
                        if (debug) console.log(text)
                    }
                }
            }

            Component {
                id: loading
                BusyIndicator {
                    size: BusyIndicatorSize.Large
                    anchors.centerIn: parent
                    running: true
                }
            }

            Component {
                id: tagListComponent
                MyList {
                    id: view
                    mdl: ListModel {}
                    // Tag search results: offer "Follow #tag" and hide composer/browser items
                    isTagSearch: true
                    width: parent.width
                    height: parent.height
                    onOpenDrawer: isPortrait ? infoPanel.open = setDrawer : infoPanel.open = true
                    anchors.fill: parent
                    currentIndex: -1 // otherwise currentItem will steal focus
                    header:  Item {
                        id: header
                        width: headerContainer.width
                        height: headerContainer.height
                        Component.onCompleted: headerContainer.parent = header
                    }

                    delegate: VisualContainer
                    Component.onCompleted: {
                        view.type = "timelines/tag/"+tlSearch.search.substring(1)
                        if (mdl.count) {
                            view.loadData("append")
                        } else {
                            view.loadData("prepend")
                        }
                    }
                }
            }

            Component {

                id: userListComponent
                    SilicaListView {
                        anchors {
                            rightMargin: isPortrait ? 0 : infoPanel.visibleSize
                            bottomMargin: isPortrait ? infoPanel.visibleSize : 0
                        }
                        y: 300
                        width: tlSearch.width
                        height: tlSearch.height
                        id: predictionResults
                        rotation: 0 // shows best matching result on the bottom
                        model: suggestedModel
                        clip: true
                        quickScroll: false
                        // Ids of the accounts in the results that the user follows
                        property var followingIds: ({})

                        // Ask which of the results the user follows, once the results have come in
                        onCountChanged: relationshipTimer.restart()
                        Timer {
                            id: relationshipTimer
                            interval: 500
                            onTriggered: {
                                var params = []
                                for (var i = 0; i < suggestedModel.count; i++)
                                    params.push({ "name": "id[]", "data": suggestedModel.get(i).account_id })
                                if (params.length === 0) return
                                relationshipWorker.sendMessage({
                                                                   "action": "accounts/relationships",
                                                                   "method": "GET",
                                                                   "mode": "relationships",
                                                                   "params": params,
                                                                   "conf": Logic.conf
                                                               })
                            }
                        }
                        WorkerScript {
                            id: relationshipWorker
                            source: "../lib/Worker.js"
                            onMessage: {
                                if (messageObject.mode !== "relationships" || !messageObject.success) return
                                var ids = {}
                                for (var i = 0; i < messageObject.following.length; i++)
                                    ids[messageObject.following[i]] = true
                                predictionResults.followingIds = ids
                            }
                        }

                        delegate: ItemUser {
                            id: userItem
                            rotation: 0
                            // Press and hold an account you follow: add it to your lists
                            menu: predictionResults.followingIds[String(model.account_id)] === true ? listMenu : null
                            Component {
                                id: listMenu
                                ContextMenu {
                                    MenuItem {
                                        text: qsTr("Add user to list")
                                        onClicked: pageStack.push(Qt.resolvedUrl("AddToListsPage.qml"), {
                                                                      "accountId": String(model.account_id),
                                                                      "accountName": "@" + model.account_acct
                                                                  })
                                    }
                                }
                            }
                            onClicked: {
                                pageStack.push(Qt.resolvedUrl("ProfilePage.qml"), {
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
                        }
                        /*onCountChanged: {
                            if (count > 0) {
                                positionViewAtBeginning(suggestedModel.count - 1, ListView.Beginning)
                            }
                        }*/
                        VerticalScrollDecorator {}
                    }
            }

            Component {
                id: wordListComponent
                MyList {
                    id: view3
                    mdl: ListModel {}
                    // Word search results render a tag timeline as well, so the
                    // same "Follow #tag" / hidden items apply
                    isTagSearch: true
                    width: parent.width
                    height: parent.height
                    onOpenDrawer:  infoPanel.open = setDrawer
                    anchors.fill: parent
                    currentIndex: -1 // otherwise currentItem will steal focus
                    header:  Item {
                        id: header
                        width: headerContainer.width
                        height: headerContainer.height
                        Component.onCompleted: headerContainer.parent = header
                    }

                    delegate: VisualContainer
                    Component.onCompleted: {
                        view3.type = "timelines/tag/"+tlSearch.search
                        if (mdl.count) {
                            view3.loadData("append")
                        } else {
                            view3.loadData("prepend")
                        }
                    }
                }
            }
        }

        MyList {
            id: tlTrending
            title: qsTr("Trending")
            type: "trends/statuses"
            mdl: Logic.modelTLtrending
            width: isPortrait ? slideshow.itemWidth : slideshow.itemWidth - Theme.itemSizeLarge
            height: slideshow.itemHeight
            onOpenDrawer: isPortrait ? infoPanel.open = setDrawer : infoPanel.open = true
        }
    }

    SlideshowView {
        id: slideshow
        width: parent.width
        height: parent.height
        itemWidth: isTablet ? Math.round(parent.width) : parent.width
        itemHeight: height
        clip: true
        model: visualModel
        onCurrentIndexChanged: {
            navigation.slideshowIndexChanged(currentIndex)
            // Hashtags: pick up hashtags followed elsewhere
            if (currentIndex === 5) tlHashtags.reloadIfStale()
            // Lists: pick up lists made or changed elsewhere
            if (currentIndex === 6) tlLists.reloadIfStale()
        }
        anchors {
            fill: parent
            top: parent.top
            rightMargin: isPortrait ? 0 : infoPanel.visibleSize
            bottomMargin: isPortrait ? infoPanel.visibleSize : 0
        }
        Component.onCompleted: {
        }
    }

    IconButton {
        id: newToot
        width: Theme.iconSizeLarge
        height: width
        visible: ( !isPortrait ? true : !infoPanel.open ) &&
                 slideshow.currentIndex !== 6 &&
                 slideshow.currentIndex !== 7 &&
                 slideshow.currentIndex !== 5
        icon.source: "image://theme/icon-l-add"
        anchors {
            right: (mainPage.isPortrait ? parent.right : infoPanel.left)
            rightMargin: isPortrait ? Theme.paddingLarge : Theme.paddingLarge * 0.8
            bottom: (mainPage.isPortrait ? infoPanel.top : parent.bottom)
            bottomMargin: Theme.paddingLarge
        }
        onClicked: {
            pageStack.push(Qt.resolvedUrl("ConversationPage.qml"), {
                               headerTitle: qsTr("New Toot"),
                               type: "new"
                           })
        }
    }
/*
    function onLinkActivated(href) {
        var test = href.split("/")
        debug = true
        if (debug) {
                console.log(href)
                console.log(JSON.stringify(test))
                console.log(JSON.stringify(test.length))
        }
        if (test.length === 5 && (test[3] === "tags" || test[3] === "tag") ) {
            tlSearch.search = "#"+decodeURIComponent(test[4])
            slideshow.positionViewAtIndex(7, ListView.SnapToItem)
            navigation.navigateTo('search')
            if (debug) console.log("search tag")

        } else if (test.length === 4 && test[3][0] === "@" ) {
            tlSearch.search = decodeURIComponent("@"+test[3].substring(1)+"@"+test[2])
            slideshow.positionViewAtIndex(7, ListView.SnapToItem)
            navigation.navigateTo('search')

        } else {
            Qt.openUrlExternally(href)
        }

    }*/
    function onLinkActivated(href) {
        if (debug) console.log("onLinkActivated: " + href)

        // Use the URL parser to detect Mastodon resource types
        var parsed = Logic.parseMastodonUrl(href)
        if (debug) console.log("Parsed URL: " + JSON.stringify(parsed))

        switch (parsed.type) {
        case "tag":
            // Navigate to tag timeline
            tlSearch.search = "#" + parsed.tag
            slideshow.positionViewAtIndex(7, ListView.SnapToItem)
            navigation.navigateTo('search')
            break

        case "profile":
            // Search for profile with full acct
            tlSearch.search = "@" + parsed.acct
            slideshow.positionViewAtIndex(7, ListView.SnapToItem)
            navigation.navigateTo('search')
            break

        case "status":
            // Resolve status URL via search API and open in ConversationPage
            resolveStatusUrl(href,false)
            break

        default:
            // Unknown URL - open externally
            Qt.openUrlExternally(href)
        }
    }
    // Resolve a status URL and open it in ConversationPage
    function resolveStatusUrl(url,encoded) {
        if ( ! encoded) url = encodeURIComponent(url)
        if (debug) console.log("Resolving status URL: " + url)
        worker.sendMessage({
            action: "v2/search",
            mode: "resolveUrl",
            params: [
                { name: "q", data: url },
                { name: "resolve", data: "true" },
                { name: "type", data: "statuses" },
                { name: "limit", data: "1" }
            ],
            conf: Logic.conf,
            originalUrl: url
        })
    }

    WorkerScript {
        id: worker
        source: "../lib/Worker.js"
        onMessage: {
            if (debug) console.log(JSON.stringify(messageObject))
            if (messageObject.action === "accounts/verify_credentials") {
                Logic.getActiveAccount().userInfo = messageObject.data
                Logic.getActiveAccount().userInfo.account_acct += "@" + (Logic.getActiveAccount()['instance'].split("//")[1])
                delete Logic.getActiveAccount().userInfo.account_id
            }
            // Handle URL resolution results
            else if (messageObject.action === "v2/search" && messageObject.mode === "resolveUrl") {
                if (messageObject.statuses && messageObject.statuses.length > 0) {
                    var status = messageObject.statuses[0]
                    if (debug) console.log("Resolved status: " + status.status_id)
                    // Open in ConversationPage
                    var m = Qt.createQmlObject('import QtQuick 2.0; ListModel { dynamicRoles:true }', Qt.application, 'InternalQmlObject')
                    pageStack.push(Qt.resolvedUrl("ConversationPage.qml"), {
                        headerTitle: qsTr("Conversation"),
                        "status_id": status.status_id,
                        "status_url": status.status_url,
                        "status_uri": status.status_uri,
                        mdl: m,
                        type: "reply"
                    })
                } else {
                    // Status not found - open URL externally
                    if (debug) console.log("Status not found, opening externally: " + messageObject.originalUrl)
                    Qt.openUrlExternally(messageObject.originalUrl)
                }
            }
        }

        function verifyCredentials() {
            sendMessage({action: "accounts/verify_credentials", conf: Logic.conf})
        }

        Component.onCompleted: verifyCredentials()
    }

    Component.onCompleted: {
        //console.log("aaa")
    }
}
