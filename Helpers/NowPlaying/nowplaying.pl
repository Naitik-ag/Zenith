#!/usr/bin/perl
# Loads Zenith's Now Playing library into Apple's perl (which MediaRemote trusts) and runs it.
# Usage: perl nowplaying.pl <path to libZenithNowPlaying.dylib> zenith_nowplaying_stream
use strict;
use warnings;
use DynaLoader;

my ($lib, $fn) = @ARGV;
die "usage: nowplaying.pl <dylib> <function>\n" unless defined $lib && defined $fn;
my $handle = DynaLoader::dl_load_file($lib, 0) or die DynaLoader::dl_error();
my $symbol = DynaLoader::dl_find_symbol($handle, $fn) or die DynaLoader::dl_error();
DynaLoader::dl_install_xsub("main::zenith_entry", $symbol);
main::zenith_entry();
