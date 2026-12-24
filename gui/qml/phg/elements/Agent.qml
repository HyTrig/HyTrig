/**
* @file Agent.qml
* @brief GUI component for an agent of a polynomial hybrid game
* @authors
*/

import org.julialang
import QtQuick
import QtQuick.Controls.Material

import "../../util"

Element {

    id: agent_frame

    element_name: "Agent"

    remove: function() {
        var name = model.name;
        phg_models.agents.removeRow(index);
        phg_game.removed("agent", name);
    }

    elementContent: [

        NameRow {

            parent: agent_frame.column
            width: parent.width
            kind: "agent"
            name: agent_frame.model.name
            rename: function(x) {
                agent_frame.model.name = x;
            }

        }

    ]

}
