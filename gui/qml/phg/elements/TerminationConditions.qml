/**
* @file TerminationConditions.qml
* @brief GUI component for the termination conditions of a polynomial hybrid game
* @authors 
*/

import org.julialang
import QtQuick
import QtQuick.Controls.Material

import "../../util"

Rectangle {

    /**
    * Show the termination conditions stored in Julia, e.g. after loading a game
    * @return   void
    */
    function refresh() {
        time_bound_field.text = phg_models.time_bound;
        time_bound_field.editingFinished();
        max_steps_field.text = phg_models.max_steps;
        max_steps_field.editingFinished();
        state_formula_field.text = phg_models.state_formula;
        state_formula_field.editingFinished();
        min_time_field.text = phg_models.min_time;
        min_time_field.editingFinished();
        moves_field.text = phg_models.moves;
        moves_field.editingFinished();
    }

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
                height: parent.height
                text: qsTr("Termination Conditions")

            }

        }

        Item {

            width: parent.width
            height: parent.height - title_row.height - parent.spacing

            Column {

                anchors.fill: parent
                anchors.margins: 5
                spacing: 10

                ContentFrame {

                    width: parent.width
                    content: [
                        Title {

                            width: parent.width
                            height: max_steps_field.height
                            text: qsTr("Max Steps")

                        },

                        Row {

                            width: parent.width
                            spacing: 10

                            RegexField {
                                id: max_steps_field
                                width: parent.width

                                text: qsTr(phg_models.max_steps)
                                default_text: qsTr("Enter maximum number of jumps (empty means unlimited)")
                                error_text: qsTr("Invalid value")
                                condition_error_text: qsTr("Invalid value")

                                regex: /^.*$/

                                action: function(x) {
                                    phg_models.max_steps = x;
                                }
                                condition: function(x) {
                                    return Julia.phg_is_condition(x, "max_steps");
                                }
                                error_value: text
                            }

                        }
                    ]

                }

                ContentFrame {

                    width: parent.width
                    content: [
                        Title {

                            width: parent.width
                            height: time_bound_field.height
                            text: qsTr("Time Bound")

                        },

                        Row {

                            width: parent.width
                            spacing: 10

                            RegexField {
                                id: time_bound_field
                                width: parent.width

                                text: qsTr(phg_models.time_bound)
                                default_text: qsTr("Enter nonnegative time bound, e.g. 2, 1.5 or 7/3")
                                error_text: qsTr("Invalid value")
                                condition_error_text: qsTr("Invalid value")

                                regex: /^.*$/

                                action: function(x) {
                                    phg_models.time_bound = x;
                                }
                                condition: function(x) {
                                    return Julia.phg_is_condition(x, "time_bound");
                                }
                                error_value: text
                            }

                        }
                    ]

                }

                ContentFrame {

                    width: parent.width
                    content: [
                        Title {

                            width: parent.width
                            height: state_formula_field.height
                            text: qsTr("State Formula")

                        },

                        Row {

                            width: parent.width
                            spacing: 10

                            RegexField {
                                id: state_formula_field
                                width: parent.width

                                text: qsTr(phg_models.state_formula)
                                default_text: qsTr("Enter state formula that ends a play (empty means none)")
                                error_text: qsTr("Invalid value")
                                condition_error_text: qsTr("Invalid value")

                                regex: /^.*$/

                                action: function(x) {
                                    phg_models.state_formula = x;
                                }
                                condition: function(x) {
                                    return Julia.phg_is_formula(x, "state");
                                }
                                error_value: text

                                Connections {
                                    target: phg_game
                                    function onNamesChanged() {
                                        state_formula_field.textChanged();
                                        state_formula_field.editingFinished();
                                    }
                                }
                            }

                        }
                    ]

                }

                ContentFrame {

                    width: parent.width
                    content: [
                        Title {

                            width: parent.width
                            height: min_time_field.height
                            text: qsTr("Minimum Cycle Time")

                        },

                        Label {

                            width: parent.width
                            wrapMode: Text.WordWrap
                            color: Material.hintTextColor
                            text: qsTr("Optional, does not end plays. Every cycle, or every run of the given number of moves, takes at least this long. The checker verifies this and uses it to bound the number of jumps. If it is empty and there is no maximum number of steps, the checker searches for a minimum cycle time.")

                        },

                        Row {

                            width: parent.width
                            spacing: 10

                            RegexField {
                                id: min_time_field
                                width: (parent.width - parent.spacing) / 2

                                text: qsTr(phg_models.min_time)
                                default_text: qsTr("Enter positive minimum time, e.g. 1/3")
                                error_text: qsTr("Invalid value")
                                condition_error_text: qsTr("Invalid value")

                                regex: /^.*$/

                                action: function(x) {
                                    phg_models.min_time = x;
                                }
                                condition: function(x) {
                                    return Julia.phg_is_condition(x, "min_time");
                                }
                                error_value: text
                            }

                            RegexField {
                                id: moves_field
                                width: (parent.width - parent.spacing) / 2

                                text: qsTr(phg_models.moves)
                                default_text: qsTr("Enter number of moves (empty means every cycle)")
                                error_text: qsTr("Invalid value")
                                condition_error_text: qsTr("Invalid value")

                                regex: /^.*$/

                                action: function(x) {
                                    phg_models.moves = x;
                                }
                                condition: function(x) {
                                    return Julia.phg_is_condition(x, "moves");
                                }
                                error_value: text
                            }

                        }
                    ]

                }

            }

        }

    }

}
