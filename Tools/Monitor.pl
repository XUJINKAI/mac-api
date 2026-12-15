use strict;
use warnings;
use DynaLoader ();
my $module = DynaLoader::dl_load_file($ARGV[0], 0) or die DynaLoader::dl_error();
my $entry = DynaLoader::dl_find_symbol($module, 'monitor') or die DynaLoader::dl_error();
DynaLoader::dl_install_xsub('main::monitor', $entry);
monitor();
