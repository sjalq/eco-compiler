/*
import Elm.Kernel.Scheduler exposing (binding, succeed, rawSpawn)
import Elm.Kernel.Utils exposing (Tuple0, Tuple2, Tuple3)
import Elm.Kernel.List exposing (fromArray)
import Eco.Kernel.Stream exposing (createChannelSource, createChannelSink, nodeReadableChannel, nodeWritableChannel, pin, withOrigin)
*/

// System — JS twin of src/eco-system/System/ (eco/system), plans/eco-system-library.md
// Appendix B.1, §3.7, Phase 10 (decision D15).
//
// The B.1 kernels return exactly the native shapes. The three `attach*` kernels at the end
// are JS-only: they are used by the Elm effect-manager bodies in System.elm, which only
// the JS backend runs (the native backend drops them and uses the C++ manager, C.1).


// --- Standard streams (created once per process, pinned) --------------------------

var _System_stdioIds = null;

function _System_stdio()
{
	if (!_System_stdioIds)
	{
		// stdin is resolved lazily (on the first read), so a program that never reads
		// it does not touch process.stdin. fds 0-2 are never closed (keepOpen).
		var stdin = __Stream_createChannelSource(__Stream_withOrigin(__Stream_nodeReadableChannel(
			function() { return process.stdin; }, { keepOpen: true }), 'stdio'));
		var stdout = __Stream_createChannelSink(__Stream_withOrigin(__Stream_nodeWritableChannel(
			function() { return process.stdout; }, { keepOpen: true }), 'stdio'));
		var stderr = __Stream_createChannelSink(__Stream_withOrigin(__Stream_nodeWritableChannel(
			function() { return process.stderr; }, { keepOpen: true }), 'stdio'));
		__Stream_pin(stdin);
		__Stream_pin(stdout);
		__Stream_pin(stderr);
		_System_stdioIds = { __stdin: stdin, __stdout: stdout, __stderr: stderr };
	}
	return _System_stdioIds;
}

// The real path of the running program: the compiled module's file when it is loaded as
// a CommonJS module, otherwise the node executable.
function _System_applicationPath()
{
	var p = (typeof module !== 'undefined' && module && module.filename) ? module.filename : process.execPath;
	try
	{
		return require('fs').realpathSync(p);
	}
	catch (e)
	{
		return p;
	}
}


// --- B.1 -------------------------------------------------------------------------------

// environmentNow : Json.Value -> ( ( String, String, String ), ( List String, Int ), ( Int, Int, Int ) )
// Not a Task: called once by System.environmentDecoder while the flags are decoded, before
// `init` (plans/eco-system-api-refactor.md D13). The JSON argument is ignored. argv: process.argv
// without the node binary, so args[0] is the program (the script) as invoked, as on the native
// target (D10).
var _System_environmentNow = function(json)
{
	var ids = _System_stdio();
	return __Utils_Tuple3(
		__Utils_Tuple3(process.platform, process.arch, _System_applicationPath()),
		__Utils_Tuple2(__List_fromArray(process.argv.slice(1)), Date.now()),
		__Utils_Tuple3(ids.__stdin, ids.__stdout, ids.__stderr)
	);
};

// environment : Task Never ( ( String, String, String ), ( List String, Int ), ( Int, Int, Int ) )
// The value environmentNow returns, built when the Task runs (System.environment).
var _System_environment = __Scheduler_binding(function(callback)
{
	callback(__Scheduler_succeed(_System_environmentNow(null)));
});

// getEnvironmentVariables : Task Never (List ( String, String ))
var _System_getEnvironmentVariables = __Scheduler_binding(function(callback)
{
	var pairs = [];
	for (var key in process.env)
	{
		pairs.push(__Utils_Tuple2(key, process.env[key]));
	}
	callback(__Scheduler_succeed(__List_fromArray(pairs)));
});

var _System_selfStartToken = null;

function _System_parseLinuxProcStatStart(pidStr)
{
	try
	{
		var line = require('fs').readFileSync('/proc/' + pidStr + '/stat', 'utf8');
		var rparen = line.lastIndexOf(')');
		if (rparen >= 0)
		{
			var fields = line.slice(rparen + 1).trim().split(/\s+/);
			if (fields.length >= 20 && fields[19])
			{
				return 'ticks:' + fields[19];
			}
		}
	}
	catch (e)
	{
	}
	return '';
}

function _System_pidAlive(pid)
{
	try
	{
		process.kill(pid, 0);
		return true;
	}
	catch (e)
	{
		return Boolean(e && e.code === 'EPERM');
	}
}

function _System_darwinStartTime(pid, done)
{
	var cancelled = false;
	var child = null;
	try
	{
		child = require('child_process').execFile(
			'/bin/ps',
			['-o', 'lstart=', '-p', String(pid)],
			{ env: { LC_ALL: 'C', TZ: 'UTC' }, encoding: 'utf8' },
			function(err, stdout)
			{
				if (cancelled)
				{
					return;
				}
				var token = (!err && typeof stdout === 'string') ? stdout.trim() : '';
				done(token);
			}
		);
	}
	catch (e)
	{
		done('');
		return undefined;
	}
	return function()
	{
		cancelled = true;
		try
		{
			if (child)
			{
				child.kill();
			}
		}
		catch (e)
		{
		}
	};
}

// processIdentity : Task Never ( Int, String )
var _System_processIdentity = __Scheduler_binding(function(callback)
{
	if (process.platform === 'linux')
	{
		callback(__Scheduler_succeed(__Utils_Tuple2(process.pid, _System_parseLinuxProcStatStart('self'))));
		return;
	}
	if (process.platform === 'darwin')
	{
		if (_System_selfStartToken !== null)
		{
			callback(__Scheduler_succeed(__Utils_Tuple2(process.pid, _System_selfStartToken)));
			return;
		}
		return _System_darwinStartTime(process.pid, function(token)
		{
			if (token)
			{
				_System_selfStartToken = token;
			}
			callback(__Scheduler_succeed(__Utils_Tuple2(process.pid, token)));
		});
	}
	callback(__Scheduler_succeed(__Utils_Tuple2(process.pid, '')));
});

// processIdentityForPid : Int -> Task Never ( Int, String )
var _System_processIdentityForPid = function(pid)
{
	return __Scheduler_binding(function(callback)
	{
		var maxPid = process.platform === 'win32' ? 4294967295 : 2147483647;
		if (typeof pid !== 'number' || !Number.isInteger(pid) || pid <= 0 || pid > maxPid)
		{
			callback(__Scheduler_succeed(__Utils_Tuple2(0, '')));
			return;
		}
		if (process.platform === 'linux')
		{
			var start = _System_parseLinuxProcStatStart(String(pid));
			if (start)
			{
				callback(__Scheduler_succeed(__Utils_Tuple2(pid, start)));
				return;
			}
			callback(__Scheduler_succeed(__Utils_Tuple2(_System_pidAlive(pid) ? pid : 0, '')));
			return;
		}
		if (process.platform === 'darwin')
		{
			if (pid === process.pid && _System_selfStartToken !== null)
			{
				callback(__Scheduler_succeed(__Utils_Tuple2(pid, _System_selfStartToken)));
				return;
			}
			if (!_System_pidAlive(pid))
			{
				callback(__Scheduler_succeed(__Utils_Tuple2(0, '')));
				return;
			}
			return _System_darwinStartTime(pid, function(token)
			{
				if (token)
				{
					if (pid === process.pid)
					{
						_System_selfStartToken = token;
					}
					callback(__Scheduler_succeed(__Utils_Tuple2(pid, token)));
					return;
				}
				callback(__Scheduler_succeed(__Utils_Tuple2(_System_pidAlive(pid) ? pid : 0, '')));
			});
		}
		callback(__Scheduler_succeed(__Utils_Tuple2(_System_pidAlive(pid) ? pid : 0, '')));
	});
};

// exitWithCode : Int -> Task Never () — ends the process at once (§3.7); pending IO is not
// waited for.
var _System_exitWithCode = function(code)
{
	return __Scheduler_binding(function(callback)
	{
		process.exit(code);
	});
};

// setExitCode : Int -> Task Never ()
var _System_setExitCode = function(code)
{
	return __Scheduler_binding(function(callback)
	{
		process.exitCode = code;
		callback(__Scheduler_succeed(__Utils_Tuple0));
	});
};


// The empty-event-loop armed bit (L-REARM): one per program run, starting armed. Cleared by
// the listener below when it fires; set only by rearmEmptyEventLoop.
var _System_emptyLoopArmed = true;

// rearmEmptyEventLoop : Task Never ()
var _System_rearmEmptyEventLoop = __Scheduler_binding(function(callback)
{
	_System_emptyLoopArmed = true;
	callback(__Scheduler_succeed(__Utils_Tuple0));
});


// --- JS-only: listeners for the Elm System manager ---------------------------------------
//
// Each is a binding that never completes; killing its process (Process.kill) detaches the
// listener. On every event it spawns `task` (a Platform.sendToSelf).

// onEmptyEventLoop (§3.7, Node 'beforeExit'; decision L-REARM, plans/program-liveness-rule.md
// §7, LIVE_005): fires only while armed, disarming first. When unarmed it schedules nothing,
// so Node exits. After firing it keeps the loop alive for one more turn, so a second
// 'beforeExit' reads the bit again even if the handler started nothing ref'd.
var _System_attachEmptyEventLoopListener = function(task)
{
	return __Scheduler_binding(function(callback)
	{
		var listener = function()
		{
			if (!_System_emptyLoopArmed)
			{
				return;
			}
			_System_emptyLoopArmed = false;
			__Scheduler_rawSpawn(task);
			setImmediate(function() {});
		};
		process.on('beforeExit', listener);
		return function()
		{
			process.removeListener('beforeExit', listener);
		};
	});
};

// onSignalInterrupt / onSignalTerminate: `signal` is "SIGINT" or "SIGTERM". While the
// listener is attached the signal no longer terminates the process. Signal listeners do
// not keep the process alive (§3.4).
var _System_attachSignalListener = F2(function(signal, task)
{
	return __Scheduler_binding(function(callback)
	{
		var listener = function()
		{
			__Scheduler_rawSpawn(task);
		};
		process.on(signal, listener);
		return function()
		{
			process.removeListener(signal, listener);
		};
	});
});
