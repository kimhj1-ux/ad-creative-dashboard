use IO::Socket::INET;
use File::Temp qw(tempfile);
use POSIX qw(SIGCHLD);
$SIG{CHLD} = 'IGNORE';

my $CURL = 'C:/Program Files/Git/mingw64/bin/curl.exe';
my $port = $ENV{PORT} || 3333;
my $root = 'C:/Users/이공이공/Desktop/ad-dashboard';

my $server = IO::Socket::INET->new(
    LocalPort => $port, Listen => 10, ReuseAddr => 1
) or die "Cannot bind port $port: $!\n";

print "Serving $root on http://localhost:$port\n";
print "Proxy: POST /api/proxy → https://api.anthropic.com/v1/messages\n";
$| = 1;

while (my $client = $server->accept) {
    my $pid = fork();
    if (!defined $pid) { close $client; next; }
    if ($pid)          { close $client; next; }

    # ── 요청 읽기 ──────────────────────────────────────────
    my $request_line = <$client>;
    unless ($request_line) { close $client; exit 0; }
    my ($method, $path) = $request_line =~ /^(\w+)\s+(\S+)/;
    $method //= 'GET'; $path //= '/';

    my %req_headers;
    while (my $line = <$client>) {
        $line =~ s/\r?\n$//;
        last if $line eq '';
        $req_headers{lc($1)} = $2 if $line =~ /^([^:]+):\s*(.+)$/;
    }

    my $body = '';
    if (my $len = $req_headers{'content-length'}) {
        read($client, $body, int($len));
    }

    # ── CORS 헤더 ─────────────────────────────────────────
    my $cors = "Access-Control-Allow-Origin: *\r\n"
             . "Access-Control-Allow-Methods: POST, GET, OPTIONS\r\n"
             . "Access-Control-Allow-Headers: Content-Type, X-Api-Key\r\n";

    if ($method eq 'OPTIONS') {
        print $client "HTTP/1.1 204 No Content\r\n${cors}\r\n";
        close $client; exit 0;
    }

    # ── /api/proxy 라우트 ─────────────────────────────────
    if ($path eq '/api/proxy' && $method eq 'POST') {
        my $api_key = $req_headers{'x-api-key'} // '';

        unless ($api_key) {
            my $err = '{"error":{"message":"X-Api-Key header missing"}}';
            respond($client, 400, "application/json", $cors, $err);
            close $client; exit 0;
        }

        # body를 임시파일에 저장 (curl -d @file)
        my ($fh, $fname) = tempfile(SUFFIX => '.json', UNLINK => 1);
        binmode $fh;
        print $fh $body;
        close $fh;

        my @cmd = (
            $CURL, '-s', '-S',
            '-X', 'POST',
            'https://api.anthropic.com/v1/messages',
            '-H', "x-api-key: $api_key",
            '-H', 'anthropic-version: 2023-06-01',
            '-H', 'Content-Type: application/json',
            '--data-binary', "\@$fname",
            '--max-time', '60',
        );

        my $result = '';
        open my $curl_out, '-|', @cmd or do {
            my $err = '{"error":{"message":"curl exec failed"}}';
            respond($client, 500, "application/json", $cors, $err);
            close $client; exit 0;
        };
        while (<$curl_out>) { $result .= $_; }
        close $curl_out;
        my $curl_exit = $?;

        if ($curl_exit != 0) {
            my $err = '{"error":{"message":"curl request failed (exit ' . ($curl_exit >> 8) . ')"}}';
            respond($client, 502, "application/json", $cors, $err);
        } else {
            # Anthropic가 4xx 반환해도 body를 그대로 전달 (클라이언트가 오류 파싱)
            respond($client, 200, "application/json", $cors, $result);
        }

        unlink $fname;
        close $client; exit 0;
    }

    # ── 정적 파일 서빙 ────────────────────────────────────
    $path =~ s/\?.*//;
    $path =~ s|^/||;
    $path = 'index.html' if $path eq '';

    my %mime = (
        html => 'text/html; charset=utf-8',
        css  => 'text/css',
        js   => 'application/javascript',
        json => 'application/json',
        png  => 'image/png',
        jpg  => 'image/jpeg', jpeg => 'image/jpeg',
        gif  => 'image/gif',  webp => 'image/webp',
        svg  => 'image/svg+xml',
    );
    my ($ext) = $path =~ /\.(\w+)$/;
    my $ct   = $mime{lc($ext // '')} // 'application/octet-stream';
    my $file = "$root/$path";

    if (-f $file) {
        open my $fh, '<:raw', $file or do {
            respond($client, 403, "text/plain", $cors, "Forbidden"); close $client; exit 0;
        };
        local $/; my $content = <$fh>;
        respond($client, 200, $ct, $cors, $content);
    } else {
        respond($client, 404, "text/plain", $cors, "Not Found: $path");
    }

    close $client;
    exit 0;
}

sub respond {
    my ($sock, $status, $ct, $cors, $body) = @_;
    my $len = do { use bytes; length($body) };
    my %status_text = (200=>'OK',204=>'No Content',400=>'Bad Request',403=>'Forbidden',404=>'Not Found',500=>'Internal Server Error',502=>'Bad Gateway');
    my $text = $status_text{$status} // 'Unknown';
    print $sock "HTTP/1.1 $status $text\r\n"
              . "${cors}"
              . "Content-Type: $ct\r\n"
              . "Content-Length: $len\r\n"
              . "\r\n"
              . $body;
}
