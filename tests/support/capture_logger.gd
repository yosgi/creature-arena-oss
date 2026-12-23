extends Logger

# Collects engine errors, warnings and error-level prints so a suite can assert there were none.
# Godot may log from worker threads, hence the mutex.

var lines: Array[String] = []
var mutex := Mutex.new()


func _log_error(function: String, file: String, line: int, code: String, rationale: String, _editor_notify: bool, error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
	mutex.lock()
	lines.append("[%d] %s %s (%s:%d %s)" % [error_type, code, rationale, file, line, function])
	mutex.unlock()


func _log_message(message: String, error: bool) -> void:
	if error:
		mutex.lock()
		lines.append(message)
		mutex.unlock()
