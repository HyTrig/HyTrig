"""
    GUI Functions

Helpers that the editors of both types of games use.

# Functions:
- `_qml_string(value)::String`: Convert a value that QML passed to a string.
- `_accepts(f)::Bool`: Whether `f` succeeds.
- `_file_path(path)::String`: Convert a file URL to a path.
- `_write_file(text, path)::String`: Write a file.
- `_replace_list!(models, list, elements, name)`: Replace the contents of an item model.

# Authors:
-
"""

"The string in a value that may come from QML."
_qml_string(value)::String = String(value isa QML.QVariant ? QML.value(value) : value)

"Whether `f` neither throws nor returns `false`."
function _accepts(f)::Bool
    try
        return f() !== false
    catch e
        e isa InterruptException && rethrow()
        return false
    end
end

"The path of a file URL. The caller decodes percent signs, see `decodeURIComponent` in QML."
_file_path(path)::String = (p = replace(_qml_string(path), r"^file://" => ""); Sys.iswindows() ? replace(p, r"^/" => "") : p)

"""
    _write_file(text, path)::String

Write `text()` to the file `path`. The file is only opened if `text` succeeds. Returns `""` on
success and an error message otherwise.
"""
function _write_file(text, path)::String
    try
        content = text()
        destination = abspath(_file_path(path))
        islink(destination) && (destination = realpath(destination))
        ispath(destination) && !isfile(destination) && error("Expected a regular file")
        # Keep the original file intact until writing and closing both succeed.
        mktemp(dirname(destination)) do temp, io
            write(io, content)
            close(io)
            isfile(destination) && chmod(temp, filemode(destination) & 0o777)
            Base.Filesystem.rename(temp, destination)
        end
        return ""
    catch e
        e isa InterruptException && rethrow()
        return sprint(showerror, e)
    end
end

"Replace all elements of `list`, which the item model `models[name]` shows."
function _replace_list!(models, list, elements, name)
    empty!(list)
    append!(list, elements)
    QML.force_model_update(models[name])
end
