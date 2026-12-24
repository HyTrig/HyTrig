/**
* @file Edge.qml
* @brief GUI component for an edge of a polynomial hybrid game
* @authors
*/

import org.julialang
import QtQuick
import QtQuick.Controls.Material

import "../../util"

Element {

    // Common width of all labels
    readonly property real label_width: label_metrics.width + 5

    id: edge_frame

    element_name: "Edge"

    remove: function() {
        phg_models.edges.removeRow(index);
    }

    TextMetrics {
        id: label_metrics
        text: qsTr("Source:")
    }

    elementContent: [

        Row {

            parent: edge_frame.column
            width: parent.width
            height: childrenRect.height
            spacing: 10

            Label {
                width: edge_frame.label_width
                height: parent.height
                verticalAlignment: Text.AlignVCenter
                text: qsTr("Source:")
            }

            Selector {
                width: (parent.width - 2 * edge_frame.label_width - 3 * parent.spacing) / 2

                model: phg_models.locations
                textRole: "name"
                valueRole: "name"

                currentIndex: {
                    count;
                    return find(edge_frame.model.source);
                }

                action: function(x) {
                    edge_frame.model.source = x;
                }
            }

            Label {
                width: edge_frame.label_width
                height: parent.height
                verticalAlignment: Text.AlignVCenter
                text: qsTr("Target:")
            }

            Selector {
                width: (parent.width - 2 * edge_frame.label_width - 3 * parent.spacing) / 2

                model: phg_models.locations
                textRole: "name"
                valueRole: "name"

                currentIndex: {
                    count;
                    return find(edge_frame.model.target);
                }

                action: function(x) {
                    edge_frame.model.target = x;
                }
            }

        },

        FormulaRow {

            parent: edge_frame.column
            width: parent.width
            label_width: edge_frame.label_width
            label: "Guard:"
            level: "constraint"
            hint: "Enter guard (empty means true)"
            formula: edge_frame.model.guard
            update: function(x) {
                edge_frame.model.guard = x;
            }

        },

        Row {

            parent: edge_frame.column
            width: parent.width
            height: childrenRect.height
            spacing: 10

            Label {
                width: edge_frame.label_width
                height: parent.height
                verticalAlignment: Text.AlignVCenter
                text: qsTr("Agent:")
            }

            Selector {
                width: (parent.width - 2 * edge_frame.label_width - 3 * parent.spacing) / 2

                model: phg_models.agents
                textRole: "name"
                valueRole: "name"

                currentIndex: {
                    count;
                    return find(edge_frame.model.agent);
                }

                action: function(x) {
                    edge_frame.model.agent = x;
                }
            }

            Label {
                width: edge_frame.label_width
                height: parent.height
                verticalAlignment: Text.AlignVCenter
                text: qsTr("Action:")
            }

            Selector {
                width: (parent.width - 2 * edge_frame.label_width - 3 * parent.spacing) / 2

                model: phg_models.actions
                textRole: "name"
                valueRole: "name"

                currentIndex: {
                    count;
                    return find(edge_frame.model.action);
                }

                action: function(x) {
                    edge_frame.model.action = x;
                }
            }

        },

        FormulaRow {

            parent: edge_frame.column
            width: parent.width
            label_width: edge_frame.label_width
            label: "Jump:"
            level: "jump"
            hint: "Enter jump, e.g. x' == x^2 + 1 (empty changes nothing)"
            tool_tip: "x' is the value of x after the jump. Variables without a primed occurrence keep their value."
            formula: edge_frame.model.jump
            update: function(x) {
                edge_frame.model.jump = x;
            }

        }

    ]

}
