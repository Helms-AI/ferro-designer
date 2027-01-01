project('ferro-designer-linux', version: '0.5.0', license: 'MIT')

python = import('python').find_installation('python3', required: true)

install_data(
  'ferro_designer_gtk4.py',
  'ferro_core_bridge.py',
  'storage_and_connectors.py',
  install_dir: get_option('datadir') / 'ferro-designer',
)
