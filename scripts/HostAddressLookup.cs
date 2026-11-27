#define TRACE
using System;
using System.Diagnostics;
using System.Net;
using System.Net.NetworkInformation;
using System.Net.Sockets;
using System.Reflection;

[assembly: AssemblyVersion("1.0.0.0")]

namespace XdeCompatibility
{
    public static class HostAddressLookup
    {
        public static bool TryResolve(string mac, out string address, out string mask)
        {
            if (String.IsNullOrWhiteSpace(mac))
                throw new ArgumentException("A host adapter MAC address is required.", "mac");
            string requested = PhysicalAddress.Parse(mac.Replace(":", "").Replace("-", "")).ToString();
            if (requested.Length != 12)
                throw new ArgumentException("Expected a six-byte Ethernet MAC address.", "mac");

            address = null;
            mask = null;
            foreach (NetworkInterface adapter in NetworkInterface.GetAllNetworkInterfaces())
            {
                if (adapter.OperationalStatus != OperationalStatus.Up ||
                    !String.Equals(adapter.GetPhysicalAddress().ToString(), requested,
                        StringComparison.OrdinalIgnoreCase))
                    continue;

                foreach (UnicastIPAddressInformation entry in adapter.GetIPProperties().UnicastAddresses)
                {
                    if (entry.Address.AddressFamily != AddressFamily.InterNetwork ||
                        IPAddress.IsLoopback(entry.Address) || entry.Address.Equals(IPAddress.Any))
                        continue;
                    byte[] bytes = entry.Address.GetAddressBytes();
                    if (bytes[0] == 169 && bytes[1] == 254)
                        continue;
                    IPAddress subnetMask = entry.IPv4Mask;
                    if (subnetMask == null || subnetMask.Equals(IPAddress.Any))
                        continue;

                    string candidateAddress = entry.Address.ToString();
                    string candidateMask = subnetMask.ToString();
                    if (address != null && (address != candidateAddress || mask != candidateMask))
                        throw new InvalidOperationException(
                            "Multiple IPv4 address/mask pairs match host MAC " + requested +
                            "; refusing to choose an arbitrary emulator route.");
                    address = candidateAddress;
                    mask = candidateMask;
                }
            }

            if (address == null)
                Trace.TraceWarning("XDE compatibility lookup: no usable IPv4 address for host MAC {0}.", requested);
            return address != null;
        }
    }
}
