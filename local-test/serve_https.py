import http.server, ssl, functools
handler = functools.partial(http.server.SimpleHTTPRequestHandler, directory='https')
httpd = http.server.ThreadingHTTPServer(('0.0.0.0', 8766), handler)
ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
ctx.load_cert_chain('server.crt', 'server.key')
httpd.socket = ctx.wrap_socket(httpd.socket, server_side=True)
httpd.serve_forever()
