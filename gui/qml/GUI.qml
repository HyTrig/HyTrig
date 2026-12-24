/**
* @file GUI.qml
* @brief Main GUI component for the HyTrig GUI
* @authors 
*/

import org.julialang
import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material
import QtQuick.Dialogs
import QtQuick.Layouts
import QtQuick.Window

import "hgt" as HGT
import "phg" as PHG
import "util"

// HyTrig application window
ApplicationWindow {

    id: main_window

    width: 1920
    minimumWidth: 1000
    height: 1080
    minimumHeight: 800

    title: qsTr("HyTrig")
    visible: true

    property bool close_confirmed: false
    onClosing: function(event) {
        if (close_confirmed) return
        event.accepted = false
        if (save_changes_dialog.visible || save_dialog.visible) return
        save_changes_dialog.action = function() {
            close_confirmed = true
            main_window.close()
        }
        save_changes_dialog.cancel = function() {}
        save_changes_dialog.open()
    }

    property string current_file: ""
    property alias save_tree_dialog: save_tree_dialog

    readonly property GameType game: game_types[game_type_selector.previous_index]
    readonly property list<GameType> game_types: [
        HGT.HGT { id: hgt_game },
        PHG.PHG { id: phg_game }
    ]

    readonly property string icon_path: "icons/" + (Material.theme == Material.Dark ? "dark/" : "light/")

    Material.theme: Material.Dark
    Material.accent: "#009682"
    Material.primary: "#009682"

    readonly property color light_background_color: (
        Material.theme == Material.Dark
        ? "#202020"
        : "#eeeeee"
    )

    Rectangle {
        id: logo
        width: menu_bar.height
        height: menu_bar.height
        anchors.left: parent.left
        anchors.top: parent.top
        color: menu_bar.background.color

        Image {
            anchors.fill: parent
            source: Qt.resolvedUrl(icon_path + "logo.png")
            fillMode: Image.PreserveAspectFit
            mipmap: true
        }
    }

    MenuBar {
        
        id: menu_bar
        width: parent.width - logo.width
        anchors.top: parent.top
        anchors.left: logo.right

        Menu {

            id: file_menu
            title: qsTr("File")

            Action {
                id: new_action
                text: qsTr("New")
                shortcut: "Ctrl+N"
                onTriggered: {
                    save_changes_dialog.action = function(x) {
                        game.clear();
                        current_file = "";
                    };
                    save_changes_dialog.cancel = function(x) {};
                    save_changes_dialog.open();
                }
            }

            Action {
                id: open_action
                text: qsTr("Open")
                shortcut: "Ctrl+O"
                onTriggered: {
                    save_changes_dialog.action = function(x) {
                        load_dialog.open();
                    };
                    save_changes_dialog.cancel = function(x) {};
                    save_changes_dialog.open();
                }
            }

            MenuSeparator {}

            Action {
                id: save_action
                text: qsTr("Save")
                shortcut: "Ctrl+S"
                onTriggered: {
                    if (current_file == "") {
                        save_dialog.action = function(x) {};
                        save_dialog.open();
                    } else {
                        if (game.save(current_file) === false) return;
                    }
                }
            }

            Action {
                id: save_as_action
                text: qsTr("Save as")
                shortcut: "Ctrl+Shift+S"
                onTriggered: {
                    save_dialog.action = function(x) {};
                    save_dialog.open();
                }
            }

            MenuSeparator {}

            Action {
                id: close_action
                text: qsTr("Exit")
                shortcut: "Ctrl+Q"
                onTriggered: main_window.close()
            }
            
        }

        Menu {

            title: qsTr("Edit")

            Action {
                id: clear_action
                text: qsTr("Clear")
                onTriggered: {
                    clear_dialog.open();
                }
            }

            Action {
                id: verify_action
                text: qsTr("Verify")
                onTriggered: {
                    var error = game.verify();
                    if (error != "") {
                        error_dialog.text = qsTr("An error occurred during verification:");
                        error_dialog.informativeText = error;
                        error_dialog.open();
                    } else {
                        game.verification_success();
                    }
                }
            }

        }

        Menu {

            title: qsTr("View")

            Action {
                id: toggle_fullscreen_action
                text: qsTr("Toggle Fullscreen")
                shortcut: "F11"
                onTriggered: {
                    main_window.visibility = main_window.visibility == Window.FullScreen ? Window.Windowed : Window.FullScreen
                }
            }

            Action {
                id: toggle_theme_action
                text: main_window.Material.theme == Material.Dark ? qsTr("Light Theme") : qsTr("Dark Theme")
                onTriggered: {
                    main_window.Material.theme = main_window.Material.theme == Material.Dark ? Material.Light : Material.Dark
                }
            }
            
        }

        Menu {
            
            title: qsTr("Help")

            Action {
                id: about_action
                text: qsTr("About")
                onTriggered: {
                    about_dialog.open();
                }
            }

        }

    }

    // Spacer below menu bar
    Rectangle {

        id: menu_bar_spacer
        width: parent.width
        height: 4
        anchors.top: menu_bar.bottom
        anchors.left: parent.left
        color: Material.accent

    }

    // Tab bar, tab content and game type selector
    SplitView {

        id: tab_content_split
        width: parent.width
        height: parent.height - menu_bar.height - menu_bar_spacer.height
        anchors.top: menu_bar_spacer.bottom
        anchors.left: parent.left

        handle: Rectangle {
            implicitWidth: 4
            implicitHeight: 4
            color: SplitHandle.pressed ? Material.accent
                : (SplitHandle.hovered ? (Material.theme == Material.Dark ? Material.color(Material.Grey, Material.Shade800)
                    : Material.color(Material.Grey, Material.Shade300)) : Material.background)
        }

        ListView {

            id: tab_bar
            SplitView.minimumWidth: 100
            SplitView.preferredWidth: 200
            height: parent.height

            model: game.tab_names

            delegate: ItemDelegate {

                id: tab_selector
                width: parent.width
                text: qsTr(model.name)
                highlighted: ListView.isCurrentItem
            
                background: Row {

                    width: parent.width
                    height: parent.height

                    // Background highlight
                    Rectangle {
                        width: parent.width - selection_indicator.width
                        height: parent.height
                        color: Material.foreground
                        opacity: tab_selector.highlighted || tab_selector.hovered ? 0.1 : 0
                    }

                    // Selection indicator
                    Rectangle {
                        id: selection_indicator
                        width: tab_selector.highlighted ? 5 : 0
                        height: parent.height
                        color: tab_selector.highlighted ? Material.accent : Material.background
                    }

                }

                onClicked: {
                    tab_bar.currentIndex = index;
                    tabs.currentIndex = index;
                    forceActiveFocus();
                }

            }

        }

        // Tab content frame
        Item {

            height: parent.height
            SplitView.minimumWidth: 500
            SplitView.fillWidth: true

            // Tab content
            StackLayout {

                id: tabs
                anchors.fill: parent
                anchors.margins: 5
                currentIndex: tab_bar.currentIndex

                children: game.tab_list

            }

        }

        // Game type selector
        Item {

            height: parent.height
            SplitView.minimumWidth: 200
            SplitView.preferredWidth: 200

            Title {

                id: game_type_title
                width: parent.width
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.margins: 10
                text: qsTr("Game Type")

            }

            ComboBox {

                id: game_type_selector

                property int previous_index: 0

                width: parent.width
                anchors.top: game_type_title.bottom
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.margins: 10
                model: ["Hybrid Game with Triggers", "Polynomial Hybrid Game"]
                
                onActivated: {
                    if (previous_index != currentIndex) {
                        // Prompt to save changes if necessary
                        save_changes_dialog.action = function(x) {
                            game.clear();
                            previous_index = currentIndex; tab_bar.currentIndex = 0; tabs.currentIndex = 0;
                            current_file = "";
                            }
                        save_changes_dialog.cancel = function(x) {
                            game_type_selector.currentIndex = previous_index;
                        }
                        save_changes_dialog.open();
                    }
                }

                Component.onCompleted: {
                    console.assert(game_types.length == game_type_selector.model.length, "Number of game types does not match number of selections");
                }

            }

            Button {

                width: parent.width
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: game.has_trees ? save_trees_button.top : parent.bottom
                anchors.margins: 10

                text: qsTr("Verify")

                onClicked: {
                    forceActiveFocus();
                    verify_action.trigger();
                }

            }

            Button {

                id: save_trees_button
                width: parent.width
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.margins: 10
                visible: game.has_trees

                text: qsTr("Save trees")

                onClicked: {
                    game.save_trees();
                }

            }

        }

    }

    // Dialogs

    MessageDialog {

        id: clear_dialog
        parentWindow: main_window

        title: qsTr("Clear all data?")
        text: qsTr("Do you really want to clear all data?")
        informativeText: qsTr("This action cannot be undone.")

        buttons: MessageDialog.Yes | MessageDialog.No

        onAccepted: {
            game.clear();
        }

    }

    MessageDialog {

        id: save_changes_dialog
        parentWindow: main_window

        // Function executed after saving or discarding changes, set before opening the dialog
        property var action: function(x) {}

        // Function executed after cancelling, set before opening the dialog
        property var cancel: function(x) {}

        title: qsTr("Save File?")
        text: current_file == "" ? qsTr("Do you want to save changes?") : qsTr("Do you want to save changes to ") + current_file + qsTr("?")
        informativeText: qsTr("Unsaved changes will be lost.")

        buttons: MessageDialog.Save | MessageDialog.Discard | MessageDialog.Cancel

        onButtonClicked: (button, role) => {
            switch (button) {
                case MessageDialog.Save:
                    if (current_file == "") {
                        save_dialog.action = action;
                        save_dialog.open();
                    } else {
                        if (game.save(current_file) === false) return;
                        action(current_file);
                    }
                    break;
                case MessageDialog.Discard:
                    action(current_file);
                    break;
                case MessageDialog.Cancel:
                    cancel(current_file);
                    close();
                    break;
            }
        }

    }

    FileDialog {

        id: save_dialog
        parentWindow: main_window

        // Function executed after saving, set before opening the dialog
        property var action: function(x) {}
        
        title: qsTr("Select a location to save the JSON file")
        
        fileMode: FileDialog.SaveFile
        currentFolder: Qt.resolvedUrl("../../examples/")
        nameFilters: ["JSON files (*.json)"]
        defaultSuffix: "json"

        onAccepted: {
            var path = selectedFile.toString();
            if (game.save(path) === false) return;
            current_file = path;
            action(path);
        }

    }

    FileDialog {

        id: load_dialog
        parentWindow: main_window

        title: qsTr("Select a JSON file to load")

        fileMode: FileDialog.OpenFile
        currentFolder: Qt.resolvedUrl("../../examples/")
        nameFilters: ["JSON files (*.json)"]
        defaultSuffix: "json"

        onAccepted: {
            var path = selectedFile.toString();
            var error = game.load(path);
            if (error != "") {
                error_dialog.text = qsTr("An error occurred while loading " + path + ":");
                error_dialog.informativeText = error;
                error_dialog.open();
            } else {
                current_file = path;
            }
        }

    }

    MessageDialog {

        id: about_dialog
        parentWindow: main_window

        title: qsTr("About HyTrig")
        text: qsTr("HyTrig")
        informativeText: qsTr("A model checker for Hybrid Games with Triggers and Polynomial Hybrid Games. See README.md for the syntax of formulas and PHG.md for polynomial games.")

        buttons: MessageDialog.Ok

    }

    MessageDialog {

        id: error_dialog
        parentWindow: main_window

        title: qsTr("Error")
        // Set before opening this dialog
        text: qsTr("")
        // Set before opening this dialog
        informativeText: qsTr("")

        buttons: MessageDialog.Ok

    }

    FileDialog {

        id: save_tree_dialog
        parentWindow: main_window

        // Function executed after saving, set before opening the dialog
        property var action: function(x) {}
        
        title: qsTr("Select a location to save the game tree")
        
        fileMode: FileDialog.SaveFile
        currentFolder: Qt.resolvedUrl("../../logs/")
        nameFilters: ["Markdown files (*.md)"]
        defaultSuffix: "md"

        onAccepted: {
            action(selectedFile.toString());
        }

    }

}
