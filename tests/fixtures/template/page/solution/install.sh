#!/bin/sh
main() {
    # @block:download
    curl -fsSLO https://example.com/tool.tar.gz
    # @block:extract
    tar xzf tool.tar.gz
    # @endblock:extract
    # @endblock
}
# @block:cd
cd /tmp
# @endblock
# @block:cdBack
cd -
# @endblock
literal @channel@ stays
