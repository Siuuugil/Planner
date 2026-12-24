import 'dart:io';
void main() => File('${File(Platform.resolvedExecutable).parent.path}\\started.txt').writeAsStringSync('ok');
