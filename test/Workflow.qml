import QtQuick
import org.julialang
import "../gui/qml"

// Drives both editors without a user, see `--smoke-test` in hytrig_gui.jl. Every step is a
// function that returns whether the next step can start
GUI {
    id: window
    // An automated run has no interactive save decision.
    close_confirmed: true

    property int ticks: 0
    property int step: 0
    readonly property var hgt: window.game_types[0]
    readonly property var phg: window.game_types[1]

    function check(condition, message) {
        if (!condition) throw Error(message)
    }

    function results(models) {
        const queries = models.queries
        const lines = []
        for (let i = 0; i < queries.rowCount(); i++) {
            lines.push(queries.data(queries.index(i, 0), models.role_result))
        }
        return lines.join(" ")
    }

    readonly property var steps: [
        function() {
            // Load, save, clear and reload the jump example, then verify it
            const path = smoke_dir + "/roundtrip.json"
            check(phg.load(smoke_phg_example) == "", "PHG load failed")
            check(phg.save(path), "PHG save failed")
            phg.clear()
            check(phg_models.queries.rowCount() === 0, "PHG clear failed")
            check(phg.load(path) == "" && phg.verify() == "", "PHG reload failed")
            return true
        },
        function() {
            if (phg.running) return false
            check(phg.results_valid, phg.status)
            check(results(phg_models) === "true false", "Unexpected PHG answers")
            console.log("PHG workflow", phg.status, results(phg_models))
            return true
        },
        function() {
            // The path is a URL with encoded characters, as from a file dialog
            const path = "file://" + smoke_dir + "/round%20trip%20%C3%A9.json"
            check(hgt.load(smoke_example) == "", "HGT load failed")
            const queries = hgt_models.queries.rowCount()
            check(queries > 0 && hgt.save(path), "HGT save failed")
            check(hgt.load("file://" + smoke_dir + "/missing.json") != "", "loading a missing file succeeded")
            check(hgt_models.queries.rowCount() === queries, "a failed load changed the game")
            hgt.clear()
            check(hgt_models.queries.rowCount() === 0 && hgt_models.max_steps == "", "HGT clear failed")
            check(hgt.load(path) == "" && hgt_models.queries.rowCount() === queries, "HGT reload failed")
            check(hgt.verify() == "" && hgt.running && hgt.verify() != "", "HGT verification did not start")
            hgt.verification_success()
            return true
        },
        function() {
            if (hgt.running) return false
            check(hgt.results_valid && hgt.has_trees, hgt.status)
            check(Julia.hgt_set_tree(0) && Julia.hgt_down_tree(0, 0) && Julia.hgt_up_tree(), "no game tree")
            check(results(hgt_models) === "false true true", "Unexpected HGT answers")
            console.log("HGT workflow", hgt.status, results(hgt_models))
            // Renaming changes the edges and makes the results obsolete
            hgt.renamed("location", smoke_location, "renamed")
            return true
        },
        function() {
            if (hgt.results_valid) return false
            check(!hgt.has_trees, "obsolete trees")
            check(hgt.verify() != "", "an undeclared location was accepted")
            console.log("HGT editor", hgt.status)
            return true
        }
    ]

    Timer {
        running: true
        repeat: true
        interval: 100
        onTriggered: {
            try {
                if (window.steps[window.step]() && ++window.step === window.steps.length) {
                    Julia.smoke_success()
                    console.log("Workflow finished")
                    stop()
                    Qt.quit()
                    return
                }
            } catch (error) {
                console.error("Workflow failed:", error.message)
                stop()
                Qt.quit()
            }
            if (window.ticks++ > 1000) {
                console.error("Workflow timed out")
                stop()
                Qt.quit()
            }
        }
    }
}
