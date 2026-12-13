import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'claude_cli_common.dart';

export 'claude_cli_common.dart';

class ClaudeCli {
  static bool get supported => Platform.isWindows || Platform.isMacOS || Platform.isLinux;

  /// 인자는 따옴표가 필요 없는 단어만 쓴다 (Windows의 claude.cmd는 셸을 거치기 때문).
  /// 지시와 데이터는 모두 표준 입력으로 보내고, 도구는 전부 막고, 빈 임시 폴더에서 실행한다.
  static const _args = [
    '-p',
    '--output-format',
    'json',
    '--no-session-persistence',
    // 사용자 PC에 설정된 MCP 서버를 띄우지 않는다 (켜질 때마다 몇 초씩 걸림)
    '--strict-mcp-config',
    '--disallowedTools',
    'Bash',
    'Edit',
    'Write',
    'Read',
    'Glob',
    'Grep',
    'WebFetch',
    'WebSearch',
    'NotebookEdit',
    'Task',
  ];

  static Future<Process> _start(String exe, List<String> args, String cwd) async {
    try {
      return await Process.start(exe, args, workingDirectory: cwd);
    } on ProcessException {
      // Windows의 npm 설치본(claude.cmd)은 셸로만 실행된다
      return Process.start(exe, args, workingDirectory: cwd, runInShell: true);
    }
  }

  static Future<(int, String, String)> _run(String exe, List<String> args, {String? stdin, Duration? timeout}) async {
    // 설정에 저장된 경로가 지워졌거나 옮겨졌으면 PATH의 claude로 (예전 폴더를 지우면 생김)
    if ((exe.contains('\\') || exe.contains('/')) && !File(exe).existsSync()) exe = 'claude';
    final dir = await Directory.systemTemp.createTemp('myplanner_ai_');
    try {
      final Process p;
      try {
        p = await _start(exe, args, dir.path);
      } on ProcessException {
        throw const ClaudeCliException(
            'claude 명령을 찾지 못했어요. Claude Code를 설치하고 터미널에서 한 번 로그인해 주세요.');
      }
      final out = _collect(p.stdout);
      final err = _collect(p.stderr);
      if (stdin != null) p.stdin.add(utf8.encode(stdin));
      await p.stdin.close();
      final code = await p.exitCode.timeout(timeout ?? const Duration(minutes: 3), onTimeout: () {
        p.kill();
        throw const ClaudeCliException('AI 응답이 너무 오래 걸려서 멈췄어요. 다시 시도해 주세요.');
      });
      return (code, await out, await err);
    } finally {
      unawaited(dir.delete(recursive: true).catchError((_) => dir));
    }
  }

  /// 출력은 UTF-8로 읽되, 한국어 Windows의 cmd 오류처럼 CP949로 온 글도 깨지지 않게 시스템 인코딩으로 다시 읽는다
  static Future<String> _collect(Stream<List<int>> s) async {
    final bytes = await s.fold<List<int>>(<int>[], (a, b) => a..addAll(b));
    try {
      return utf8.decode(bytes);
    } on FormatException {
      return systemEncoding.decode(bytes);
    }
  }

  /// [prompt]를 보내고 답 JSON 객체를 돌려준다.
  static Future<Map<String, dynamic>> ask(String prompt, {String executable = 'claude', String? model}) async {
    final (code, out, err) =
        await _run(executable, [..._args, if (model != null && model.isNotEmpty) ...['--model', model]], stdin: prompt);
    if (out.trim().isEmpty) {
      throw ClaudeCliException(
          code == 0 ? 'Claude CLI가 아무 답도 하지 않았어요.' : 'Claude CLI 실행 실패: ${err.trim()}');
    }
    return parseCliOutput(out);
  }

  /// 연결 확인용 (`claude --version`)
  static Future<String> version({String executable = 'claude'}) async {
    final (code, out, err) = await _run(executable, ['--version'], timeout: const Duration(seconds: 20));
    if (code != 0) throw ClaudeCliException('claude 실행 실패: ${err.trim()}');
    return out.trim();
  }
}
