/**
* @file Element.qml
* @brief GUI component for a framed element of the HyTrig GUI
* @authors 
*/

import QtQuick
import QtQuick.Controls.Material

Item {

    // Data model of the element, passed automatically when used as a delegate
    required property var model
    // Index of the element in the list, passed automatically when used as a delegate
    required property int index

    required property string element_name

    // Items to be displayed inside the element frame below the header
    property list<Item> elementContent: []

    // Function executed when the remove button is clicked
    required property var remove

    property alias column: column

    // Default header with element name and remove button
    readonly property list<Item> header: [
        
        Row {

            width: parent.width
            spacing: 5

            Title {
                width: parent.width - remove_button.width - parent.spacing
                height: parent.height
                text: qsTr(element_name)
                horizontalAlignment: Text.AlignHCenter
            }

            Button {
                id: remove_button
                text: qsTr("Remove")
                onClicked: {
                    remove();
                }
            }

        }

    ]

    height: column.implicitHeight + column.anchors.margins * 2 + back.anchors.margins * 2

    // Make the cells of the grid view at least as high as this element
    function fit_view() {
        if (GridView.view && typeof GridView.view.fit === "function") {
            GridView.view.fit(height);
        }
    }

    onHeightChanged: fit_view()
    Component.onCompleted: fit_view()
    
    Rectangle {

        id: back
        anchors.fill: parent
        anchors.margins: 5

        color: light_background_color
        border.color: Material.accent
        border.width: 2
        radius: 5

        Column {

            id: column
            anchors.fill: parent
            anchors.margins: 15

            spacing: 10

            children: [
                ...header,
                ...elementContent
            ]

        }

    }

}
