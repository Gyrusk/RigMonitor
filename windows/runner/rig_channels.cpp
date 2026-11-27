// Native channels for the Windows host:
//   rigmon/sensors    – CPU load / clock / per-core load (PDH), RAM, network bytes
//   rigmon/protection – DPAPI protect / unprotect for the TLS private key
#include <winsock2.h>
#include <ws2ipdef.h>
#include <windows.h>
#include <iphlpapi.h>
#include <netioapi.h>
#include <pdh.h>
#include <pdhmsg.h>
#include <wincrypt.h>

#include <algorithm>
#include <memory>
#include <string>
#include <vector>

#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>

#include "rig_channels.h"
#include "utils.h"

namespace {

using flutter::EncodableList;
using flutter::EncodableMap;
using flutter::EncodableValue;

class CpuCounters {
 public:
  CpuCounters() {
    if (PdhOpenQueryW(nullptr, 0, &query_) != ERROR_SUCCESS) {
      query_ = nullptr;
      return;
    }
    // English names work on every display language.
    PdhAddEnglishCounterW(query_, L"\\Processor Information(_Total)\\% Processor Utility", 0, &utility_);
    PdhAddEnglishCounterW(query_, L"\\Processor Information(_Total)\\% Processor Performance", 0, &performance_);
    PdhAddEnglishCounterW(query_, L"\\Processor Information(_Total)\\Processor Frequency", 0, &frequency_);
    PdhAddEnglishCounterW(query_, L"\\Processor Information(*)\\% Processor Utility", 0, &cores_);
    PdhCollectQueryData(query_);
  }

  ~CpuCounters() {
    if (query_) PdhCloseQuery(query_);
  }

  void Sample(EncodableMap& out) {
    if (!query_ || PdhCollectQueryData(query_) != ERROR_SUCCESS) return;
    double load = 0, perf = 0, freq = 0;
    if (Read(utility_, &load)) {
      out[EncodableValue("cpuLoad")] = EncodableValue(load > 100 ? 100.0 : load);
    }
    if (Read(performance_, &perf) && Read(frequency_, &freq) && freq > 0) {
      out[EncodableValue("cpuClockMhz")] = EncodableValue(freq * perf / 100.0);
    }
    EncodableList cores;
    DWORD size = 0, count = 0;
    if (cores_ && PdhGetFormattedCounterArrayW(cores_, PDH_FMT_DOUBLE | PDH_FMT_NOCAP100, &size, &count, nullptr) == PDH_MORE_DATA) {
      std::vector<BYTE> buffer(size);
      auto* items = reinterpret_cast<PDH_FMT_COUNTERVALUE_ITEM_W*>(buffer.data());
      if (PdhGetFormattedCounterArrayW(cores_, PDH_FMT_DOUBLE | PDH_FMT_NOCAP100, &size, &count, items) == ERROR_SUCCESS) {
        // Instances look like "0,3"; skip "_Total" and "0,_Total".
        std::vector<std::pair<int, double>> ordered;
        for (DWORD i = 0; i < count; ++i) {
          std::wstring name = items[i].szName;
          if (name.find(L"_Total") != std::wstring::npos) continue;
          const auto comma = name.find(L',');
          const int index = _wtoi(comma == std::wstring::npos ? name.c_str() : name.c_str() + comma + 1);
          double value = items[i].FmtValue.doubleValue;
          ordered.emplace_back(index, value > 100 ? 100.0 : value);
        }
        std::sort(ordered.begin(), ordered.end());
        for (const auto& core : ordered) cores.emplace_back(core.second);
      }
    }
    out[EncodableValue("coreLoads")] = EncodableValue(cores);
  }

 private:
  bool Read(PDH_HCOUNTER counter, double* value) {
    if (!counter) return false;
    PDH_FMT_COUNTERVALUE formatted{};
    if (PdhGetFormattedCounterValue(counter, PDH_FMT_DOUBLE | PDH_FMT_NOCAP100, nullptr, &formatted) != ERROR_SUCCESS ||
        formatted.CStatus != PDH_CSTATUS_VALID_DATA) {
      return false;
    }
    *value = formatted.doubleValue;
    return true;
  }

  PDH_HQUERY query_ = nullptr;
  PDH_HCOUNTER utility_ = nullptr;
  PDH_HCOUNTER performance_ = nullptr;
  PDH_HCOUNTER frequency_ = nullptr;
  PDH_HCOUNTER cores_ = nullptr;
};

std::string CpuName() {
  wchar_t name[256] = {};
  DWORD size = sizeof(name);
  if (RegGetValueW(HKEY_LOCAL_MACHINE, L"HARDWARE\\DESCRIPTION\\System\\CentralProcessor\\0",
                   L"ProcessorNameString", RRF_RT_REG_SZ, nullptr, name, &size) != ERROR_SUCCESS) {
    return "";
  }
  std::string text = Utf8FromUtf16(name);
  while (!text.empty() && text.back() == ' ') text.pop_back();
  return text;
}

void Network(EncodableMap& out) {
  PMIB_IF_TABLE2 table = nullptr;
  if (GetIfTable2(&table) != NO_ERROR || !table) return;
  ULONG64 in = 0, outBytes = 0;
  for (ULONG i = 0; i < table->NumEntries; ++i) {
    const auto& row = table->Table[i];
    if (row.Type == IF_TYPE_SOFTWARE_LOOPBACK || row.OperStatus != IfOperStatusUp ||
        !row.InterfaceAndOperStatusFlags.HardwareInterface ||
        row.InterfaceAndOperStatusFlags.FilterInterface) {
      continue;
    }
    in += row.InOctets;
    outBytes += row.OutOctets;
  }
  FreeMibTable(table);
  out[EncodableValue("netIn")] = EncodableValue(static_cast<int64_t>(in));
  out[EncodableValue("netOut")] = EncodableValue(static_cast<int64_t>(outBytes));
}

void Memory(EncodableMap& out) {
  MEMORYSTATUSEX status{};
  status.dwLength = sizeof(status);
  if (!GlobalMemoryStatusEx(&status)) return;
  const double mb = 1024.0 * 1024.0;
  out[EncodableValue("ramTotalMb")] = EncodableValue(status.ullTotalPhys / mb);
  out[EncodableValue("ramUsedMb")] = EncodableValue((status.ullTotalPhys - status.ullAvailPhys) / mb);
}

std::unique_ptr<flutter::MethodChannel<EncodableValue>> g_sensors;
std::unique_ptr<flutter::MethodChannel<EncodableValue>> g_protection;
std::unique_ptr<CpuCounters> g_cpu;

}  // namespace

void RegisterRigChannels(flutter::BinaryMessenger* messenger) {
  g_cpu = std::make_unique<CpuCounters>();
  g_sensors = std::make_unique<flutter::MethodChannel<EncodableValue>>(
      messenger, "rigmon/sensors", &flutter::StandardMethodCodec::GetInstance());
  g_sensors->SetMethodCallHandler([](const auto& call, auto result) {
    if (call.method_name() == "cpuName") {
      result->Success(EncodableValue(CpuName()));
      return;
    }
    if (call.method_name() != "sample") {
      result->NotImplemented();
      return;
    }
    EncodableMap out;
    g_cpu->Sample(out);
    Memory(out);
    Network(out);
    result->Success(EncodableValue(out));
  });

  g_protection = std::make_unique<flutter::MethodChannel<EncodableValue>>(
      messenger, "rigmon/protection", &flutter::StandardMethodCodec::GetInstance());
  g_protection->SetMethodCallHandler([](const auto& call, auto result) {
    const bool protect = call.method_name() == "protect";
    if (!protect && call.method_name() != "unprotect") {
      result->NotImplemented();
      return;
    }
    const auto* argument = call.arguments() ? std::get_if<std::vector<uint8_t>>(call.arguments()) : nullptr;
    if (!argument || argument->empty() || argument->size() > 1024 * 1024) {
      result->Error("input", "The protected value is invalid.");
      return;
    }
    auto input = *argument;
    DATA_BLOB source{static_cast<DWORD>(input.size()), input.data()};
    DATA_BLOB output{};
    const BOOL ok = protect
        ? CryptProtectData(&source, L"Rig Monitor host key", nullptr, nullptr,
                           nullptr, CRYPTPROTECT_UI_FORBIDDEN, &output)
        : CryptUnprotectData(&source, nullptr, nullptr, nullptr,
                             nullptr, CRYPTPROTECT_UI_FORBIDDEN, &output);
    SecureZeroMemory(input.data(), input.size());
    if (!ok) {
      result->Error("protection", "Windows could not access the protected key.");
      return;
    }
    result->Success(EncodableValue(std::vector<uint8_t>(output.pbData, output.pbData + output.cbData)));
    SecureZeroMemory(output.pbData, output.cbData);
    LocalFree(output.pbData);
  });
}
