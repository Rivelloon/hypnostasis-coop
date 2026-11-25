"""Private x64 Windows debugger. Captures only its own child; changes no registry.

Preserves unhandled exceptions and exit status. Dumps stay in test evidence.
API references: Microsoft Learn MiniDumpWriteDump, DEBUG_EVENT, debugger main loop.
"""
import argparse
import ctypes as C
from ctypes import wintypes as W
import json
import msvcrt
from pathlib import Path
import struct
import subprocess
import sys

P = C.c_void_p
D = W.DWORD
Q = C.c_uint64

class Record(C.Structure):
    _fields_ = [('code', D), ('flags', D), ('nested', P), ('address', P),
                ('count', D), ('parameters', Q * 15)]
class ExceptionInfo(C.Structure):
    _fields_ = [('record', Record), ('first_chance', D)]
class CreateInfo(C.Structure):
    _fields_ = [('file', P), ('process', P), ('thread', P), ('base', P),
                ('debug_offset', D), ('debug_size', D), ('tls', P),
                ('start', P), ('name', P), ('unicode', W.WORD)]
class DebugString(C.Structure):
    _fields_ = [('address', P), ('unicode', W.WORD), ('length', W.WORD)]
class Data(C.Union):
    _fields_ = [('exception', ExceptionInfo), ('create', CreateInfo),
                ('exit_code', D), ('file', P), ('string', DebugString)]
class Event(C.Structure):
    _fields_ = [('code', D), ('pid', D), ('tid', D), ('data', Data)]
class ModuleInfo(C.Structure):
    _fields_ = [('base', P), ('size', D), ('entry', P)]
class ExceptionPointers(C.Structure):
    _fields_ = [('record', P), ('context', P)]
class DumpException(C.Structure):
    _pack_ = 4
    _fields_ = [('thread', D), ('pointers', C.POINTER(ExceptionPointers)), ('client', W.BOOL)]

assert C.sizeof(P) == 8 and C.sizeof(Event) == 176
k = C.WinDLL('kernel32', use_last_error=True)
ps = C.WinDLL('psapi', use_last_error=True)
dbg = C.WinDLL('dbghelp', use_last_error=True)
def api(lib, name, args, result=W.BOOL):
    fn = getattr(lib, name); fn.argtypes = args; fn.restype = result; return fn
wait = api(k, 'WaitForDebugEvent', [C.POINTER(Event), D])
resume = api(k, 'ContinueDebugEvent', [D, D, D])
close = api(k, 'CloseHandle', [P])
open_thread = api(k, 'OpenThread', [D, W.BOOL, D], P)
get_context = api(k, 'GetThreadContext', [P, P])
read_memory = api(k, 'ReadProcessMemory', [P, P, P, C.c_size_t, C.POINTER(C.c_size_t)])
enum_modules = api(ps, 'EnumProcessModulesEx', [P, P, D, C.POINTER(D), D])
module_info = api(ps, 'GetModuleInformation', [P, P, C.POINTER(ModuleInfo), D])
module_name = api(ps, 'GetModuleFileNameExW', [P, P, W.LPWSTR, D], D)
write_dump = api(dbg, 'MiniDumpWriteDump', [P, D, P, D, C.POINTER(DumpException), P, P])
exit_process = api(k, 'ExitProcess', [D], None)
attach = api(k, 'DebugActiveProcess', [D])
sym_initialize = api(dbg, 'SymInitializeW', [P, W.LPCWSTR, W.BOOL])
sym_cleanup = api(dbg, 'SymCleanup', [P])
stack_walk = api(dbg, 'StackWalk64', [D, P, P, P, P, P, P, P, P])

def walk_stack(process, tid, context, module_rows):
    thread = open_thread(0x48, False, tid)
    if not thread: return []
    frames = []
    try:
        if not sym_initialize(process, '', True): return []
        frame = C.create_string_buffer(4096)
        ctx = C.create_string_buffer(1248)
        aligned = (C.addressof(ctx)+15) & ~15
        C.memmove(aligned, context, 1232)
        # STACKFRAME64 begins with five ADDRESS64 (offset:u64, segment:u16, mode:i32).
        for frame_offset, context_offset in [(0,248),(32,160),(48,152)]:
            struct.pack_into('<Q', frame, frame_offset, C.c_uint64.from_address(context+context_offset).value)
            struct.pack_into('<I', frame, frame_offset+12, 3)
        for _ in range(64):
            if not stack_walk(0x8664, process, thread, frame, aligned, None,
                              C.cast(dbg.SymFunctionTableAccess64,P), C.cast(dbg.SymGetModuleBase64,P), None): break
            address = struct.unpack_from('<Q',frame,0)[0]
            if not address: break
            row = {'address': hex(address)}
            module = next((m for m in module_rows if 'base' in m and m['base']<=address<m['base']+m['size']),None)
            if module: row.update(module=module['path'], offset=hex(address-module['base']))
            if frames and row == frames[-1]: break
            frames.append(row)
        sym_cleanup(process)
    finally: close(thread)
    return frames

def modules(process):
    array = (P * 2048)(); needed = D()
    if not enum_modules(process, array, C.sizeof(array), C.byref(needed), 3):
        return [{'error': C.get_last_error()}]
    rows = []
    for module in array[:min(2048, needed.value // 8)]:
        info = ModuleInfo(); name = C.create_unicode_buffer(32768)
        if module_info(process, module, C.byref(info), C.sizeof(info)):
            module_name(process, module, name, len(name))
            rows.append({'path': name.value, 'base': info.base, 'size': info.size})
    return rows

def capture(process, event, prefix):
    record = event.data.exception.record
    rows = modules(process)
    address = record.address or 0
    fault = next((dict(row, offset=address-row['base']) for row in rows
                  if 'base' in row and row['base'] <= address < row['base']+row['size']), None)
    raw = C.create_string_buffer(1248)
    context = (C.addressof(raw) + 15) & ~15
    C.c_uint32.from_address(context+48).value = 0x10001f
    thread = open_thread(0x48, False, event.tid)
    context_ok = bool(thread and get_context(thread, context))
    if thread: close(thread)
    pointers = ExceptionPointers(C.addressof(record), context)
    exception = DumpException(event.tid, C.pointer(pointers), False)
    with prefix.with_suffix('.dmp').open('xb') as stream:
        ok = bool(write_dump(process, event.pid, msvcrt.get_osfhandle(stream.fileno()),
                             0x1000 | 0x20 | 0x40, C.byref(exception) if context_ok else None, None, None))
        error = C.get_last_error() if not ok else 0
    result = {'pid': event.pid, 'thread_id': event.tid, 'code': hex(record.code),
              'address': hex(address), 'first_chance': event.data.exception.first_chance,
              'parameters': list(record.parameters)[:min(record.count, 15)],
              'fault_module': fault, 'context_captured': context_ok,
              'dump_written': ok, 'dump_error': error, 'modules': rows}
    if context_ok:
        result['rip'] = hex(C.c_uint64.from_address(context+248).value)
        result['rsp'] = hex(C.c_uint64.from_address(context+152).value)
        result['stack'] = walk_stack(process, event.tid, context, rows)
    prefix.with_suffix('.json').write_text(json.dumps(result, indent=2), encoding='utf-8')
    print('NATIVE_CRASH_CAPTURE', json.dumps({key: result[key] for key in
          ['code', 'address', 'fault_module', 'context_captured', 'dump_written']}), flush=True)

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--dump-prefix', type=Path, required=True)
    parser.add_argument('--attach-pid', type=int)
    parser.add_argument('command', nargs=argparse.REMAINDER)
    args = parser.parse_args()
    command = args.command[1:] if args.command[:1] == ['--'] else args.command
    assert bool(command) != bool(args.attach_pid)
    args.dump_prefix.parent.mkdir(parents=True, exist_ok=True)
    assert not args.dump_prefix.with_suffix('.json').exists()
    startup = subprocess.STARTUPINFO()
    startup.dwFlags |= subprocess.STARTF_USESHOWWINDOW
    startup.wShowWindow = 0
    # Create normally before attaching: do not enable Windows' startup debug heap.
    child = None if args.attach_pid else subprocess.Popen(command, startupinfo=startup, stdout=sys.stdout, stderr=sys.stderr)
    pid = args.attach_pid if args.attach_pid else child.pid
    if not attach(pid):
        if child:
            child.terminate(); child.wait(timeout=15)
        raise C.WinError(C.get_last_error())
    args.dump_prefix.with_suffix('.child.json').write_text(json.dumps({'pid': pid, 'command': command,
        'debug_mode': 'attach-owned-running-pid' if args.attach_pid else 'create-normal-then-attach-owned-pid'}), encoding='utf-8')
    process = None; captured = False; initial_break = True
    while True:
        event = Event()
        if not wait(C.byref(event), 1000):
            if C.get_last_error() == 121: continue
            raise C.WinError(C.get_last_error())
        status = 0x10002
        if event.code == 3:
            process = event.data.create.process
            if event.data.create.file: close(event.data.create.file)
        elif event.code == 6:
            if event.data.file: close(event.data.file)
        elif event.code == 8 and process:
            string = event.data.string
            size = string.length * (2 if string.unicode else 1)
            if 0 < size <= 131070:
                data = C.create_string_buffer(size); copied = C.c_size_t()
                if read_memory(process, string.address, data, size, C.byref(copied)):
                    value = data.raw[:copied.value].decode('utf-16-le' if string.unicode else 'utf-8', errors='replace')
                    print(value.rstrip('\x00'), end='', flush=True)
        elif event.code == 1:
            exception = event.data.exception
            if exception.record.code == 0x80000003 and initial_break:
                initial_break = False
            else:
                status = 0x80010001
                if not exception.first_chance and not captured:
                    capture(process, event, args.dump_prefix); captured = True
        elif event.code == 5:
            code = event.data.exit_code
            resume(event.pid, event.tid, status)
            print('NATIVE_DEBUG_CHILD_EXIT', code, flush=True)
            exit_process(code)
        if not resume(event.pid, event.tid, status): raise C.WinError(C.get_last_error())

if __name__ == '__main__': main()
