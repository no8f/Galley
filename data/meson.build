desktop_conf = configuration_data()
desktop_conf.set('APP_ID', app_id)

desktop_file = configure_file(
  input: app_id + '.desktop.in',
  output: app_id + '.desktop',
  configuration: desktop_conf,
  install: true,
  install_dir: join_paths(datadir, 'applications'),
)

desktop_utils = find_program('desktop-file-validate', required: false)
if desktop_utils.found()
  test('Validate desktop file', desktop_utils, args: [desktop_file])
endif

metainfo_file = configure_file(
  input: app_id + '.metainfo.xml.in',
  output: app_id + '.metainfo.xml',
  configuration: desktop_conf,
  install: true,
  install_dir: join_paths(datadir, 'metainfo'),
)

appstreamcli = find_program('appstreamcli', required: false)
if appstreamcli.found()
  test(
    'Validate metainfo file',
    appstreamcli,
    args: ['validate', '--no-net', '--explain', metainfo_file],
  )
endif

gschema_file = files(app_id + '.gschema.xml')
install_data(
  gschema_file,
  install_dir: join_paths(datadir, 'glib-2.0', 'schemas'),
)

compile_schemas = find_program('glib-compile-schemas', required: false)
if compile_schemas.found()
  test(
    'Validate schema file',
    compile_schemas,
    args: ['--strict', '--dry-run', meson.current_source_dir()],
  )
endif

compiled_schemas = gnome.compile_schemas(
  depend_files: gschema_file,
)

install_data(
  'icons/hicolor/scalable/apps/' + app_id + '.svg',
  install_dir: join_paths(datadir, 'icons', 'hicolor', 'scalable', 'apps'),
)

install_data(
  'icons/hicolor/symbolic/apps/' + app_id + '-symbolic.svg',
  install_dir: join_paths(datadir, 'icons', 'hicolor', 'symbolic', 'apps'),
)

install_data(
  'language-specs/typst.lang',
  install_dir: join_paths(datadir, 'gtksourceview-5', 'language-specs'),
)

install_data(
  'snippets/typst.snippets',
  install_dir: join_paths(datadir, 'gtksourceview-5', 'snippets'),
)

app_resources = gnome.compile_resources(
  'galley-resources',
  'resources.gresource.xml',
  source_dir: meson.current_source_dir(),
  c_name: 'galley',
)
