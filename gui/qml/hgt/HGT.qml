/**
* @file HGT.qml
* @brief Hybrid Games with Triggers type of game in the HyTrig GUI
* @authors 
*/

import org.julialang
import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Material

import ".."
import "../util"
import "elements" as Elements

GameType {

    game_type_name: "HGT"

    tab_names: ListModel {
        ListElement { name: "Agents" }
        ListElement { name: "Actions" }
        ListElement { name: "Variables" }
        ListElement { name: "Triggers" }
        ListElement { name: "Locations" }
        ListElement { name: "Edges" }
        ListElement { name: "Term. Conditions" }
        ListElement { name: "Queries" }
    }

    // Whether a verification is running in the background
    property bool running: false
    // Whether the query results belong to the current game
    property bool results_valid: false
    // Message of the last verification
    property string status: ""

    has_trees: results_valid

    tab_list: [
        ElementTab {

            id: agent_tab

            tab_name: "Agents"
            element_name: "Agent"

            add: function() {
                hgt_models.agents.appendRow({name: generate_name("agent")});
                namesChanged();
            }

            model: hgt_models.agents
            delegate: Elements.Agent {
                width: agent_tab.cellWidth
            }

        },

        ElementTab {

            id: action_tab

            tab_name: "Actions"
            element_name: "Action"

            add: function() {
                hgt_models.actions.appendRow({name: generate_name("action")});
                namesChanged();
            }

            model: hgt_models.actions
            delegate: Elements.Action {
                width: action_tab.cellWidth
            }

        },

        ElementTab {

            id: variable_tab

            tab_name: "Variables"
            element_name: "Variable"

            add: function() {
                hgt_models.variables.appendRow({name: generate_name("v"), expression: ""});
                namesChanged();
            }

            model: hgt_models.variables
            delegate: Elements.Variable {
                width: variable_tab.cellWidth
            }

        },

        ElementTab {

            id: trigger_tab

            tab_name: "Triggers"
            element_name: "Trigger"

            add: function() {
                hgt_models.triggers.appendRow({agent: "", trigger: ""})
            }

            model: hgt_models.triggers
            delegate: Elements.Trigger {
                width: trigger_tab.cellWidth
            }

        },

        ElementTab {

            id: location_tab
            cellWidth: 700

            tab_name: "Locations"
            element_name: "Location"

            add: function() {
                // Variables are added to the flow one by one in the location
                hgt_models.locations.appendRow({
                    name: generate_name("l"),
                    initial: hgt_models.locations.rowCount() == 0,
                    invariant: "",
                    flow: []
                });
                namesChanged();
            }

            model: hgt_models.locations
            delegate: Elements.Location {
                width: location_tab.cellWidth
            }

            ButtonGroup {
                id: hgt_initial_location_group
            }

        },

        ElementTab {

            id: edge_tab
            cellWidth: 700

            tab_name: "Edges"
            element_name: "Edge"

            add: function() {
                // Variables are added to the jump one by one in the edge
                hgt_models.edges.appendRow({
                    source: "",
                    target: "",
                    guard: "",
                    agent: "",
                    action: "",
                    jump: []
                });
            }

            model: hgt_models.edges
            delegate: Elements.Edge {
                width: edge_tab.cellWidth
            }

        },

        Elements.TerminationConditions {

            id: termination_conditions_tab

        },

        ElementTab {

            id: query_tab
            cellWidth: 700

            tab_name: "Queries"
            element_name: "Query"

            add: function() {
                hgt_models.queries.appendRow({formula: "", result: ""});
                results_valid = false;
            }

            toolbar: [
                BusyIndicator {
                    height: cancel_button.height
                    width: height
                    running: hgt_game.running
                    visible: hgt_game.running
                },
                Button {
                    id: cancel_button
                    text: qsTr("Cancel")
                    visible: hgt_game.running
                    onClicked: {
                        hgt_game.cancel();
                        status = qsTr("Verification cancelled.");
                    }
                },
                Label {
                    height: cancel_button.height
                    verticalAlignment: Text.AlignVCenter
                    text: qsTr(status)
                    color: results_valid || hgt_game.running ? Material.foreground : Material.hintTextColor
                }
            ]

            model: hgt_models.queries
            delegate: Elements.Query {
                width: query_tab.cellWidth
            }

        }
    ]

    game_viewer: HGTViewer {
        id: hgt_viewer
    }

    clear: function () {
        Julia.hgt_clear();
        reset();
    }

    save: function (file) {
        return report(qsTr("An error occurred while saving:"), Julia.hgt_save(decodeURIComponent(file)));
    }

    load: function (file) {
        // The current game is kept if an error occurs
        var error = Julia.hgt_load(decodeURIComponent(file));
        if (error == "") {
            reset();
        }
        return error;
    }

    verify: function () {
        var error = Julia.hgt_verify();
        if (error == "") {
            running = true;
            results_valid = false;
            status = qsTr("Checking queries…");
        }
        return error;
    }

    verification_success: function () {
        // Open query tab to show the progress of the verification
        tab_bar.currentIndex = 7;
        tabs.currentIndex = 7;
    }

    generate_name: function (base) {
        var i = 0;
        while (!Julia.hgt_name_available(base + i.toString())) {
            i++;
        }
        return base + i.toString();
    }

    save_trees: function() {
        save_tree_dialog.action = function(path) {
            report(qsTr("An error occurred while saving:"), Julia.hgt_save_trees(decodeURIComponent(path)));
        }
        save_tree_dialog.open();
    }

    /**
    * Show an error message unless it is empty
    * @param    {string}    text - what failed
    * @param    {string}    error - error message, "" on success
    * @return   {bool}      whether there was no error
    */
    function report(text, error) {
        if (error != "") {
            error_dialog.text = text;
            error_dialog.informativeText = error;
            error_dialog.open();
        }
        return error == "";
    }

    /**
    * Show another game after it was changed in Julia
    * @return   void
    */
    function reset() {
        running = false;
        results_valid = false;
        status = "";
        termination_conditions_tab.refresh();
        namesChanged();
    }

    /**
    * Stop the running verification
    * @return   void
    */
    function cancel() {
        Julia.hgt_cancel();
        running = false;
    }

    /**
    * Update references to an element after it was renamed
    * @param    {string}    kind - "agent", "action", "location" or "variable"
    * @param    {string}    old_name - previous name
    * @param    {string}    new_name - new name
    * @return   void
    */
    function renamed(kind, old_name, new_name) {
        Julia.hgt_rename(kind, old_name, new_name);
        namesChanged();
    }

    /**
    * Clear references to an element after it was removed
    * @param    {string}    kind - "agent", "action", "location" or "variable"
    * @param    {string}    name - name of the removed element
    * @return   void
    */
    function removed(kind, name) {
        Julia.hgt_removed(kind, name);
        namesChanged();
    }

    // Signal to revalidate fields after names of variables, agents, actions or locations changed
    signal namesChanged()

    // Poll the background verification, which only runs during these calls
    Timer {
        interval: 10
        running: hgt_game.running
        repeat: true
        onTriggered: {
            var response = Julia.hgt_poll();
            if (response == "") {
                return;
            }
            var data = JSON.parse(response);
            hgt_game.running = false;
            hgt_game.status = data.message;
            if (data.status == "done") {
                var queries = hgt_models.queries;
                for (var i = 0; i < data.results.length && i < queries.rowCount(); i++) {
                    queries.setData(queries.index(i, 0), data.results[i], hgt_models.role_result);
                }
                hgt_game.results_valid = true;
            }
        }
    }

    // Hide results once the game differs from the verified one
    Timer {
        interval: 1000
        running: hgt_game.results_valid
        repeat: true
        onTriggered: {
            if (!Julia.hgt_results_current()) {
                hgt_game.results_valid = false;
                hgt_game.status = qsTr("The game changed after verification. Verify again.");
            }
        }
    }

}
