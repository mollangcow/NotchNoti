#!/usr/bin/perl
# NotchNoti의 MediaHelper.dylib을 Apple이 서명한 perl 안에 불러들여 실행한다.
# 사용법: /usr/bin/perl media-helper.pl <MediaHelper.dylib 절대 경로>
# 환경 변수 NN_MEDIA_MODE=get 이면 한 번만 출력하고 끝낸다.
use strict;
use warnings;
use DynaLoader;

my $path = shift or die "MediaHelper.dylib 경로가 필요합니다\n";
my $lib = DynaLoader::dl_load_file($path, 0) or die "불러오기 실패: " . DynaLoader::dl_error() . "\n";
my $sym = DynaLoader::dl_find_symbol($lib, "nn_media_main") or die "nn_media_main 없음\n";
DynaLoader::dl_install_xsub("main::nn_media_main", $sym);
nn_media_main();
