"""Run gallery-dl with connection checks on resolved addresses, including redirects."""
import ipaddress
import sys
import gallery_dl


def public_only(event, args):
    if event == "socket.connect":
        address = ipaddress.ip_address(args[1][0])
        if not address.is_global or address.is_multicast:
            raise PermissionError("Private address")


sys.addaudithook(public_only)
gallery_dl.main()
