import QtQuick 2.2
import Sailfish.Silica 1.0
import "../lib/API.js" as Logic
import "./components/"

// All toots with one hashtag, newest first like the other timelines.
// Opened from the Hashtags list; swipe back (or use the back indicator)
// to return to the list.
Page {
    id: hashtagPage

    property string tag: ""

    allowedOrientations: Orientation.All

    MyList {
        id: list
        title: "#" + hashtagPage.tag
        description: qsTr("Hashtag")
        clip: true
        mdl: ListModel {}
        type: "timelines/tag/" + encodeURIComponent(hashtagPage.tag)
        vars: {}
        conf: Logic.conf
        anchors.fill: parent
    }
}
