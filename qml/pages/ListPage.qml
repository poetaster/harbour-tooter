import QtQuick 2.2
import Sailfish.Silica 1.0
import "../lib/API.js" as Logic
import "./components/"

// The toots from the accounts in one list, newest first like the other
// timelines. Opened from the Lists page; swipe back to return to it.
Page {
    id: listPage

    property string listId: ""
    property string listTitle: ""

    allowedOrientations: Orientation.All

    MyList {
        id: list
        title: listPage.listTitle
        description: qsTr("List")
        clip: true
        mdl: ListModel {}
        type: "timelines/list/" + listPage.listId
        vars: {}
        conf: Logic.conf
        anchors.fill: parent
    }
}
