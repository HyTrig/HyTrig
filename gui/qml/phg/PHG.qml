/**
* @file PHG.qml
* @brief Polynomial Hybrid Games type of game in the HyTrig GUI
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

    game_type_name: "PHG"

    tab_names: ListModel {
        ListElement { name: "Agents" }
        ListElement { name: "Actions" }
        ListElement { name: "Variables" }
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
    // Seconds per solver call and for the whole verification
    property string timeout: "120"

    tab_list: [
        ElementTab {

            id: agent_tab

            tab_name: "Agents"
            element_name: "Agent"

            add: function() {
                phg_models.agents.appendRow({name: generate_name("agent")});
                namesChanged();
            }

            model: phg_models.agents
            delegate: Elements.Agent {
                width: agent_tab.cellWidth
            }

        },

        ElementTab {

            id: action_tab

            tab_name: "Actions"
            element_name: "Action"

            add: function() {
                phg_models.actions.appendRow({name: generate_name("action")});
                namesChanged();
            }

            model: phg_models.actions
            delegate: Elements.Action {
                width: action_tab.cellWidth
            }

        },

        ElementTab {

            id: variable_tab
            cellWidth: 700

            tab_name: "Variables"
            element_name: "Variable"

            add: function() {
                phg_models.variables.appendRow({name: generate_name("x"), constraint: ""});
                namesChanged();
            }

            model: phg_models.variables
            delegate: Elements.Variable {
                width: variable_tab.cellWidth
            }

        },

        ElementTab {

            id: location_tab
            cellWidth: 700

            tab_name: "Locations"
            element_name: "Location"

            add: function() {
                phg_models.locations.appendRow({
                    name: generate_name("l"),
                    initial: phg_models.locations.rowCount() == 0,
                    invariant: "",
                    flow: ""
                });
                namesChanged();
            }

            model: phg_models.locations
            delegate: Elements.Location {
                width: location_tab.cellWidth
            }

            ButtonGroup {
                id: phg_initial_location_group
            }

        },

        ElementTab {

            id: edge_tab
            cellWidth: 700

            tab_name: "Edges"
            element_name: "Edge"

            add: function() {
                phg_models.edges.appendRow({
                    source: "",
                    target: "",
                    guard: "",
                    agent: "",
                    action: "",
                    jump: ""
                });
            }

            model: phg_models.edges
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
                phg_models.queries.appendRow({formula: "", result: ""});
                results_valid = false;
            }

            toolbar: [
                Label {
                    height: timeout_field.height
                    verticalAlignment: Text.AlignVCenter
                    text: qsTr("Timeout (s):")
                },
                TextField {
                    id: timeout_field
                    width: 100
                    text: timeout
                    validator: IntValidator { bottom: 1 }
                    ToolTip.visible: hovered
                    ToolTip.delay: 500
                    ToolTip.text: qsTr("Limit for each solver call and for the whole verification")
                    onTextChanged: {
                        timeout = text;
                    }
                },
                BusyIndicator {
                    height: timeout_field.height
                    width: height
                    running: phg_game.running
                    visible: phg_game.running
                },
                Label {
                    height: timeout_field.height
                    verticalAlignment: Text.AlignVCenter
                    text: qsTr(status)
                    color: results_valid || running ? Material.foreground : Material.hintTextColor
                }
            ]

            model: phg_models.queries
            delegate: Elements.Query {
                width: query_tab.cellWidth
            }

        }
    ]

    game_viewer: GameViewer {
        reset: function() {}
        set: function(i) {}
    }

    clear: function() {
        Julia.phg_clear();
        termination_conditions_tab.refresh();
        results_valid = false;
        status = "";
    }

    save: function(file) {
        var error = Julia.phg_save(decodeURIComponent(file));
        if (error != "") {
            error_dialog.text = qsTr("An error occurred while saving:");
            error_dialog.informativeText = error;
            error_dialog.open();
            return false;
        }
        return true;
    }

    load: function(file) {
        var error = Julia.phg_load(decodeURIComponent(file));
        if (error == "") {
            termination_conditions_tab.refresh();
            results_valid = false;
            status = "";
            namesChanged();
        }
        return error;
    }

    verify: function() {
        var error = Julia.phg_verify(timeout);
        if (error == "") {
            running = true;
            results_valid = false;
            status = qsTr("Checking progress and queries…");
        }
        return error;
    }

    verification_success: function() {
        // Open query tab to show the progress of the verification
        tab_bar.currentIndex = 6;
        tabs.currentIndex = 6;
    }

    generate_name: function(base) {
        var i = 0;
        while (!Julia.phg_name_available(base + i.toString())) {
            i++;
        }
        return base + i.toString();
    }

    save_trees: function() {}

    /**
    * Update references to an element after it was renamed
    * @param    {string}    old_name - previous name
    * @param    {string}    new_name - new name
    * @return   void
    */
    function renamed(kind, old_name, new_name) {
        Julia.phg_rename(kind, old_name, new_name);
        namesChanged();
    }

    /**
    * Clear references to an element after it was removed
    * @param    {string}    name - name of the removed element
    * @return   void
    */
    function removed(kind, name) {
        Julia.phg_removed(kind, name);
        namesChanged();
    }

    // Signal to revalidate fields after names of variables, agents, actions or locations changed
    signal namesChanged()

    // Poll the background verification, which only runs during these calls
    Timer {
        interval: 10
        running: phg_game.running
        repeat: true
        onTriggered: {
            var response = Julia.phg_poll();
            if (response == "") {
                return;
            }
            var data = JSON.parse(response);
            phg_game.running = false;
            phg_game.status = data.message;
            if (data.status == "done") {
                var queries = phg_models.queries;
                for (var i = 0; i < data.results.length && i < queries.rowCount(); i++) {
                    queries.setData(queries.index(i, 0), data.results[i], phg_models.role_result);
                }
                phg_game.results_valid = true;
            }
        }
    }

    // Hide results once the game differs from the verified one
    Timer {
        interval: 1000
        running: phg_game.results_valid
        repeat: true
        onTriggered: {
            if (!Julia.phg_results_current()) {
                phg_game.results_valid = false;
                phg_game.status = qsTr("The game changed after verification. Verify again.");
            }
        }
    }

}
