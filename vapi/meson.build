fs = import('fs')
vapigen = find_program('vapigen')

girdir = join_paths(get_option('prefix'), get_option('datadir'), 'gir-1.0')
if not fs.exists(join_paths(girdir, 'PapersDocument-4.0.gir'))
  girdir = '/usr/share/gir-1.0'
endif

pps_doc_gir = join_paths(girdir, 'PapersDocument-4.0.gir')
pps_view_gir = join_paths(girdir, 'PapersView-4.0.gir')

pps_doc_vapi = custom_target(
  'papers-document-4.0.vapi',
  input: ['PapersDocument-4.0.metadata'],
  output: 'papers-document-4.0.vapi',
  command: [
    vapigen,
    '--library=papers-document-4.0',
    '--metadatadir=' + meson.current_source_dir(),
    '--pkg=gio-2.0',
    '--pkg=gtk4',
    '--pkg=gdk-pixbuf-2.0',
    '--pkg=cairo',
    '--directory=' + meson.current_build_dir(),
    pps_doc_gir,
  ],
)

pps_view_vapi = custom_target(
  'papers-view-4.0.vapi',
  input: ['PapersView-4.0.metadata'],
  output: 'papers-view-4.0.vapi',
  depends: pps_doc_vapi,
  command: [
    vapigen,
    '--library=papers-view-4.0',
    '--metadatadir=' + meson.current_source_dir(),
    '--vapidir=' + meson.current_build_dir(),
    '--pkg=papers-document-4.0',
    '--pkg=gio-2.0',
    '--pkg=gtk4',
    '--pkg=gdk-pixbuf-2.0',
    '--pkg=cairo',
    '--girdir=' + girdir,
    '--directory=' + meson.current_build_dir(),
    pps_view_gir,
  ],
)

vapi_builddir = meson.current_build_dir()
