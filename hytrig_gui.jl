using Pkg

Base.active_project() == joinpath(@__DIR__, "Project.toml") || Pkg.activate(@__DIR__)


using JSON3, DataStructures, QML, Logging

include("src/hgtmc.jl")
using .HgtMc

include("gui/gui.jl")

# Build and run QML GUI

qml_file = joinpath(dirname(@__FILE__), "gui", "qml", "GUI.qml")

"""
    ListModelResetLogger

Filters out the benign `row 0 is out of range for listmodel` warning that QML.jl
emits whenever a Qt view queries its "no current item" sentinel index against a
`JuliaItemModel`. This fires (harmlessly) whenever a tab is force-refreshed via
the `model = []; model = X` pattern used after loading a game, since QML.jl
converts Qt's -1 "no selection" index to a Julia row of 0 and reports it as
out-of-range instead of treating it as a normal "nothing selected" query.
"""
struct ListModelResetLogger <: Logging.AbstractLogger
    logger::Logging.AbstractLogger
end

Logging.min_enabled_level(l::ListModelResetLogger) = Logging.min_enabled_level(l.logger)
Logging.shouldlog(l::ListModelResetLogger, level, _module, group, id) = Logging.shouldlog(l.logger, level, _module, group, id)
Logging.catch_exceptions(l::ListModelResetLogger) = Logging.catch_exceptions(l.logger)

function Logging.handle_message(l::ListModelResetLogger, level, message, _module, group, id, file, line; kwargs...)
    if _module === QML && level == Logging.Warn && string(message) == "row 0 is out of range for listmodel"
        return
    end
    Logging.handle_message(l.logger, level, message, _module, group, id, file, line; kwargs...)
end

global_logger(ListModelResetLogger(current_logger()))

@qmlfunction hgt_set_tree hgt_up_tree hgt_down_tree hgt_save_tree hgt_save_trees
@qmlfunction hgt_is_formula hgt_is_closed hgt_name_available hgt_rename hgt_removed
@qmlfunction hgt_save hgt_load hgt_clear hgt_verify hgt_poll hgt_cancel hgt_results_current
@qmlfunction phg_name_available phg_is_formula phg_is_condition phg_rename phg_removed
@qmlfunction phg_save phg_load phg_clear phg_verify phg_poll phg_results_current

smoke = ARGS == ["--smoke-test"]
const smoke_passed = Ref(false)
smoke_success() = (smoke_passed[] = true)
@qmlfunction smoke_success
smoke_dir = smoke ? mktempdir() : ""
loadqml(
    smoke ? joinpath(@__DIR__,"test","Workflow.qml") : qml_file,
    smoke_dir=smoke_dir,
    smoke_example=joinpath(@__DIR__,"examples/hgt/small_examples/bouncing_ball.json"),
    # A location of this example that an edge uses
    smoke_location=smoke ? JSON3.read(read(joinpath(@__DIR__,"examples/hgt/small_examples/bouncing_ball.json"), String)).edges[1].source : "",
    roles=roles,
    hgt_models=hgt_models,
    phg_models=phg_models,
    smoke_phg_example=joinpath(@__DIR__,"examples/phg/jump.json"),
)

exec()
smoke && !smoke_passed[] && exit(1)
