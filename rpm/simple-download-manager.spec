Name:           simple-download-manager
Version:        1.4.6
Release:        1%{?dist}
Summary:        A simple desktop download manager for aria2, torrents, and yt-dlp

License:        MIT
URL:            https://github.com/gskumar-lab/simple-download-manager
Source0:        %{name}-%{version}.tar.gz

BuildRequires:  gcc-c++
BuildRequires:  make
BuildRequires:  qt6-qtbase-devel
BuildRequires:  qt6-qtdeclarative-devel

Requires:       qt6-qtbase
Requires:       qt6-qtdeclarative
Requires:       aria2
Requires:       curl
Requires:       jq
Recommends:     ffmpeg
Recommends:     libnotify
Recommends:     nodejs
Suggests:       yt-dlp
Suggests:       fzf

%description
A one-window Qt 6 / QML desktop download manager and JSON CLI wrapper
supporting HTTP(S), FTP, magnet, .torrent, and yt-dlp media downloads.

%prep
%setup -q

%build
mkdir -p build
cd build
qmake6 ../simple-download-manager.pro PREFIX=%{_prefix}
%make_build

%install
rm -rf $RPM_BUILD_ROOT
install -Dm755 build/%{name} %{buildroot}%{_bindir}/%{name}
install -Dm755 data/integrated-downloader.sh %{buildroot}%{_datadir}/%{name}/integrated-downloader.sh
install -Dm644 pkgbuild/%{name}.desktop %{buildroot}%{_datadir}/applications/%{name}.desktop
install -Dm644 pkgbuild/%{name}.svg %{buildroot}%{_datadir}/icons/hicolor/scalable/apps/%{name}.svg

%files
%license LICENSE
%doc README.md
%{_bindir}/%{name}
%{_datadir}/%{name}/integrated-downloader.sh
%{_datadir}/applications/%{name}.desktop
%{_datadir}/icons/hicolor/scalable/apps/%{name}.svg

%changelog
* Wed Dec 30 2026 SanthoshKumar G <gskumar25792@gmail.com> - 1.4.6-1
- Fix GUI app updates to use pkexec when non-interactive instead of terminal sudo
- Add --debug stderr logging and logs CLI command

* Wed Dec 30 2026 SanthoshKumar G <gskumar25792@gmail.com> - 1.4.2-1
- Improve font readability, contrast, and themed dropdown submenus across all pop-ups

* Wed Dec 30 2026 SanthoshKumar G <gskumar25792@gmail.com> - 1.4.1-1
- Fix GitHub update check repository URL (oma-qdl) and add git tags API fallback

* Wed Dec 30 2026 SanthoshKumar G <gskumar25792@gmail.com> - 1.4.0-1
- Compartmentalize QML UI dialogs and add Settings tabs (General, Help, Logs)
- Add browser extension, XDG Portal picker, close confirmation, updater, and AppImage script

* Sun Dec 13 2026 SanthoshKumar G <gskumar25792@gmail.com> - 1.3.3-1
- Add dependency status indicator, verification, and cross-distro install dialog/CLI
- Align packaging dependencies and always install latest official yt-dlp from GitHub

* Thu Dec 10 2026 SanthoshKumar G <gskumar25792@gmail.com> - 1.3.2-1
- Align footer boxes and controls consistently across window and text sizes
- Add automated QML footer box alignment tests

* Thu Dec 10 2026 SanthoshKumar G <gskumar25792@gmail.com> - 1.3.1-1
- Add + button inside the URL input box to browse and select a .torrent file

* Thu Dec 10 2026 SanthoshKumar G <gskumar25792@gmail.com> - 1.3.0-1
- Rebrand project to Simple Download Manager (simple-download-manager)

* Wed Dec 02 2026 SanthoshKumar G <gskumar25792@gmail.com> - 1.2.8-1
- Auto-install official yt-dlp binary and nodejs runtime on non-Arch distros, replacing outdated copies
- Switch yt-dlp to Suggests in Debian/RPM packaging

* Wed Dec 02 2026 SanthoshKumar G <gskumar25792@gmail.com> - 1.2.7-1
- Add cross-distribution packaging and Qt 6.2/6.4 compatibility fixes
