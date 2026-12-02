project(
  'galley',
  ['vala', 'c'],
  version: '0.1.0',
  meson_version: '>= 1.1.0',
  license: 'GPL-3.0-or-later',
  default_options: [
    'warning_level=1',
    'c_std=gnu11',
  ],
)

gnome = import('gnome')

app_id = 'io.github.no8f.Galley'
resource_path = '/io/github/no8f/Galley'

prefix = get_option('prefix')
bindir = join_paths(prefix, get_option('bindir'))
datadir = join_paths(prefix, get_option('datadir'))
pkgdatadir = join_paths(datadir, meson.project_name())

gio_dep = dependency('gio-2.0', version: '>= 2.74')
gmodule_dep = dependency('gmodule-2.0', version: '>= 2.74')
gtk_dep = dependency('gtk4', version: '>= 4.14')
adw_dep = dependency('libadwaita-1', version: '>= 1.8')
gtksource_dep = dependency('gtksourceview-5', version: '>= 5.18')
spelling_dep = dependency('libspelling-1', version: '>= 0.4')
webkit_dep = dependency('webkitgtk-6.0')
pps_doc_dep = dependency('papers-document-4.0')
pps_view_dep = dependency('papers-view-4.0')

conf = configuration_data()
conf.set_quoted('APP_ID', app_id)
conf.set_quoted('RESOURCE_PATH', resource_path)
conf.set_quoted('VERSION', meson.project_version())
conf.set_quoted('GETTEXT_PACKAGE', meson.project_name())
conf.set_quoted('LOCALEDIR', join_paths(prefix, get_option('localedir')))
conf.set_quoted('PKGDATADIR', pkgdatadir)
conf.set_quoted('BUILDDIR_DATA', join_paths(meson.current_build_dir(), 'data'))

config_h = configure_file(
  output: 'config.h',
  configuration: conf,
)

subdir('vapi')
subdir('data')
subdir('src')

gnome.post_install(
  glib_compile_schemas: true,
  gtk_update_icon_cache: true,
  update_desktop_database: true,
)
