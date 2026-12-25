project(
    'agents',
    'vala', 'c',
    version: '27.0',
    meson_version: '>= 0.58.0'
)

gettext_name = 'com.oculusdesktop.panel.' + meson.project_name()
i18n = import('i18n')

prefix = get_option('prefix')
libdir = prefix / get_option('libdir')

add_global_arguments('-DGETTEXT_PACKAGE="@0@"'.format(gettext_name), language:'c')
add_project_arguments('-DG_LOG_DOMAIN="com.oculusdesktop.panel.agents"', language:'c')

wingpanel_dep = dependency('wingpanel-9')
wingpanel_indicatorsdir = wingpanel_dep.get_variable('indicatorsdir', pkgconfig_define: ['libdir', libdir])

config_data = configuration_data()
config_data.set_quoted('LOCALEDIR', prefix / get_option('localedir'))
config_data.set_quoted('GETTEXT_PACKAGE', gettext_name)
config_file = configure_file(
    input: 'src/Config.vala.in',
    output: '@BASENAME@',
    configuration: config_data
)

indicator_sources = files(
    'src/Indicator.vala',
    'src/Sessions.vala',
    'src/Agents.vala',
    'src/PopoverWidget.vala'
)

plug_deps = [
    dependency('glib-2.0'),
    dependency('gio-2.0'),
    dependency('gobject-2.0'),
    dependency('json-glib-1.0'),
    dependency('granite-7'),
    dependency('gtk4', version: '>= 4.22'),
    meson.get_compiler('c').find_library('m', required: false),
    meson.get_compiler('vala').find_library('posix'),
    wingpanel_dep
]

shared_module(
    meson.project_name(),
    indicator_sources,
    config_file,
    dependencies: plug_deps,
    install: true,
    install_dir : wingpanel_indicatorsdir
)

subdir('data')
subdir('tests')
