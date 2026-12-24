/**
* @file ElementTab.qml
* @brief GUI component for a tab of elements of the HyTrig GUI
* @authors 
*/

import QtQuick
import QtQuick.Controls.Material

Rectangle {

    required property string tab_name
    required property string element_name
    
    // Function executed when the add button is clicked
    required property var add

    property alias model: elements.model
    property alias delegate: elements.delegate
    property alias cellWidth: elements.cellWidth
    // Optional items displayed in a row between the title and the elements
    property list<Item> toolbar: []

    color: Material.background
    border.width: 2
    border.color: Material.accent

    Column {

        anchors.fill: parent
        spacing: 20

        Row {

            id: title_row
            width: parent.width
            height: tab_title.implicitHeight + topPadding + bottomPadding
            topPadding: 10
            bottomPadding: 10
            leftPadding: 20

            TabTitle {
                
                id: tab_title
                width: parent.width - add_button.width - 2 * parent.leftPadding
                height: parent.height
                text: qsTr(tab_name)

            }

            Button {

                id: add_button
                height: parent.height
                text: qsTr("Add " + element_name)
                Material.foreground: "#ffffff"
                Material.background: hovered ? Material.accent : Material.primary
                onClicked: {
                    add();
                }

            }

        }

        Row {

            id: toolbar_row
            visible: toolbar.length > 0
            leftPadding: 20
            spacing: 10
            children: toolbar

        }

        Item {

            width: parent.width
            height: parent.height - title_row.height - parent.spacing - (toolbar_row.visible ? toolbar_row.height + parent.spacing : 0)

            // Grid view displaying the elements in the tab
            GridView {

                id: elements
                anchors.fill: parent
                anchors.margins: 5
                anchors.rightMargin: grid_scrollBar.width + grid_scrollBar.anchors.margins
                clip: true
                cellWidth: 350
                // All cells are as high as the highest element created so far, so no element overlaps the next row
                cellHeight: Math.max(tallest, currentItem ? currentItem.height : 0)
                currentIndex: 0

                property real tallest: 0

                // Called by elements when they are created or change their height
                function fit(height) {
                    if (height > tallest) {
                        tallest = height;
                    }
                }

                onModelChanged: {
                    tallest = 0;
                }

                remove: Transition {
                    ParallelAnimation {
                        NumberAnimation { properties: "opacity,scale"; to: 0; duration: 200 }
                    }
                }

                removeDisplaced: Transition {
                    NumberAnimation { properties: "x,y"; duration: 300 }
                }

                ScrollBar.vertical: grid_scrollBar

            }

            ScrollBar {
                id: grid_scrollBar
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                anchors.right: parent.right
                anchors.margins: 5
                policy: ScrollBar.AlwaysOn
            }

        }

    }

}
