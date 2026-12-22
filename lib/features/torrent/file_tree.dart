// The files of a torrent as a tree with checkboxes (boards T1 and I8).
import 'package:flutter/material.dart';

import '../../core/channel/api.g.dart';
import '../../core/theme/app_theme.dart' hide FileKind;
import '../../shared/widgets/trawl_ink_well.dart';

/// One line of the tree: a folder with every file under it, or one file.
class FileNode {
  FileNode(this.name, this.depth, [this.file]);
  final String name;
  final int depth;
  final TorrentFile? file;

  /// The files this line stands for.
  final indexes = <int>[];
  var size = 0;

  bool get isFolder => file == null;
}

/// A folder while the tree is being built. Children are folders and files.
class _Dir {
  _Dir(this.node);
  final FileNode? node;
  final dirs = <String, _Dir>{};
  final children = <Object>[];
}

/// The tree flattened in the order it is drawn. Folders keep the order their first file
/// appears in. Built once per file list, never in `build`.
List<FileNode> fileNodes(List<TorrentFile> files) {
  final root = _Dir(null);
  for (final f in files) {
    final parts = f.path.split('/');
    var dir = root;
    for (var i = 0; i < parts.length - 1; i++) {
      dir = dir.dirs.putIfAbsent(parts[i], () {
        final d = _Dir(FileNode(parts[i], i));
        dir.children.add(d);
        return d;
      });
      dir.node!.indexes.add(f.index);
      dir.node!.size += f.size;
    }
    dir.children.add(
      FileNode(parts.last, parts.length - 1, f)
        ..indexes.add(f.index)
        ..size = f.size,
    );
  }
  final out = <FileNode>[];
  void walk(_Dir d) {
    for (final c in d.children) {
      if (c is _Dir) {
        out.add(c.node!);
        walk(c);
      } else {
        out.add(c as FileNode);
      }
    }
  }

  walk(root);
  return out;
}

/// Without the folder that holds everything, as the details page draws it (board I8).
List<FileNode> withoutRoot(List<FileNode> nodes) =>
    nodes.length > 1 && nodes.first.isFolder && nodes.skip(1).every((n) => n.depth > 0)
    ? [
        for (final n in nodes.skip(1))
          FileNode(n.name, n.depth - 1, n.file)
            ..indexes.addAll(n.indexes)
            ..size = n.size,
      ]
    : nodes;

/// The files whose path holds [text], flat, each named by its whole path.
List<FileNode> matchingFiles(List<TorrentFile> files, String text) {
  final q = text.toLowerCase();
  return [
    for (final f in files)
      if (f.path.toLowerCase().contains(q))
        FileNode(f.path, 0, f)
          ..indexes.add(f.index)
          ..size = f.size,
  ];
}

/// Checked, unchecked, or (null) partly checked.
bool? checkState(FileNode n, Set<int> selected) {
  var on = 0;
  for (final i in n.indexes) {
    if (selected.contains(i)) on++;
  }
  return on == 0 ? false : (on == n.indexes.length ? true : null);
}

/// Checkbox, icon, name and one detail line. Indented 24 per level.
class FileRow extends StatelessWidget {
  const FileRow({super.key, required this.node, required this.value, required this.detail, required this.onToggle, this.onTap});

  final FileNode node;
  final bool? value;
  final String detail;
  final VoidCallback onToggle;

  /// The row itself. Defaults to [onToggle].
  final VoidCallback? onTap;

  static const double _indent = 24;
  static const int _deepest = 4;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final depth = node.depth > _deepest ? _deepest : node.depth;
    return TrawlInkWell.row(
      onTap: onTap ?? onToggle,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56),
        child: Padding(
          padding: EdgeInsets.fromLTRB(TrawlSpace.xs + depth * _indent, TrawlSpace.xs, TrawlSpace.lg, TrawlSpace.xs),
          child: Row(
            children: [
              Semantics(
                label: 'Download ${node.name}',
                child: Checkbox(value: value, tristate: true, onChanged: (_) => onToggle()),
              ),
              Icon(
                node.isFolder ? Icons.folder_open_rounded : Icons.insert_drive_file_rounded,
                size: 20,
                color: cs.onSurfaceVariant,
              ),
              const SizedBox(width: TrawlSpace.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(node.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: tt.titleSmall),
                    Text(
                      detail,
                      style: tt.bodySmall!.copyWith(color: cs.onSurfaceVariant, fontFeatures: const [FontFeature.tabularFigures()]),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The card around a list of rows, as the boards group them.
BoxDecoration cardDecoration(ColorScheme cs) => BoxDecoration(
  color: cs.surfaceContainer,
  borderRadius: TrawlShape.cardR,
  border: Border.all(color: cs.outlineVariant),
);
