# The indicator's own sources against a fake oculus-agent and session records of the test's own
test_schemas = custom_target(
    'gschemas.compiled',
    output: 'gschemas.compiled',
    command: [find_program('glib-compile-schemas'), '--targetdir=@OUTDIR@', meson.current_source_dir()],
    build_by_default: false,
)

agents_test = executable(
    'agents-test',
    'AgentsTest.vala',
    indicator_sources,
    config_file,
    dependencies: plug_deps,
    build_by_default: false,
    install: false,
)

test('indicator', agents_test,
    depends: test_schemas,
    env: [
        'GSETTINGS_SCHEMA_DIR=' + meson.current_build_dir(),
        'GSETTINGS_BACKEND=memory',
    ],
    timeout: 60,
)
