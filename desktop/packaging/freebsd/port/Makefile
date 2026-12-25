# FreeBSD Port for Cupo (sysutils/cupo)
# Native AI agent quota, rate-limit, and token monitor with first-class FreeBSD & Daemonarchy support.

PORTNAME=	cupo
DISTVERSIONPREFIX=	v
DISTVERSION=	1.0.0
CATEGORIES=	sysutils

MAINTAINER=	support@fnxlabs.net.ar
COMMENT=	Native AI agent quota, rate-limit, and token monitor
WWW=		https://github.com/dgcosenza/cupo

LICENSE=	MIT
LICENSE_FILE=	${WRKSRC}/LICENSE

USES=		cargo pkgconfig
USE_GITHUB=	yes
GH_ACCOUNT=	dgcosenza
GH_PROJECT=	cupo

CARGO_CARGOTOML=	${WRKSRC}/desktop/Cargo.toml
CARGO_CARGOLOCK=	${WRKSRC}/desktop/Cargo.lock
CARGO_WRKSRC=		${WRKSRC}/desktop

OPTIONS_DEFINE=		GUI HYPRLAND WAYBAR
OPTIONS_DEFAULT=	GUI HYPRLAND WAYBAR
OPTIONS_SUB=		yes

GUI_DESC=		Build Tauri v2 GTK3/WebKitGTK GUI (disable for CLI-only cupo-probe)
HYPRLAND_DESC=		Install Daemonarchy/Hyprland window rules and keybindings
WAYBAR_DESC=		Install Waybar JSONC module and dynamic theme stylesheet

GUI_USES=		desktop-file-utils gnome
GUI_USE=		GNOME=cairo,gdkpixbuf2,gtk3
GUI_BUILD_DEPENDS=	npm:www/npm
GUI_LIB_DEPENDS=	libayatana-appindicator3.so:devel/libayatana-appindicator \
			libsecret-1.so:security/libsecret \
			libwebkit2gtk-4.1.so:www/webkit2-gtk@41
GUI_RUN_DEPENDS=	hicolor-icon-theme>0:misc/hicolor-icon-theme \
			xdg-utils>0:devel/xdg-utils
GUI_CARGO_BUILD_ARGS=	--workspace
GUI_CARGO_BUILD_ARGS_OFF=	-p cupo-cli --bin cupo-probe

HYPRLAND_RUN_DEPENDS=	Hyprland:x11-wm/hyprland
WAYBAR_RUN_DEPENDS=	waybar:x11/waybar

pre-build-GUI-on:
	cd ${WRKSRC}/desktop/ui && npm ci --no-audit --no-fund && npm run build

do-install:
	${INSTALL_PROGRAM} ${CARGO_TARGET_DIR}/${CARGO_BUILD_TARGET}/release/cupo-probe \
		${STAGEDIR}${PREFIX}/bin/cupo-probe

do-install-GUI-on:
	@${MKDIR} ${STAGEDIR}${PREFIX}/libexec/cupo
	${INSTALL_PROGRAM} ${CARGO_TARGET_DIR}/${CARGO_BUILD_TARGET}/release/cupo \
		${STAGEDIR}${PREFIX}/libexec/cupo/cupo-bin
	${INSTALL_SCRIPT} ${WRKSRC}/desktop/packaging/freebsd/daemonarchy/cupo-wayland-freebsd.sh \
		${STAGEDIR}${PREFIX}/bin/cupo
	@${MKDIR} ${STAGEDIR}${PREFIX}/share/applications
	${INSTALL_DATA} ${WRKSRC}/desktop/packaging/freebsd/daemonarchy/net.fnxlabs.cupo.desktop \
		${STAGEDIR}${PREFIX}/share/applications/net.fnxlabs.cupo.desktop
.for sz in 16 24 32 48 64 128 256 512
	@${MKDIR} ${STAGEDIR}${PREFIX}/share/icons/hicolor/${sz}x${sz}/apps
	${INSTALL_DATA} ${WRKSRC}/desktop/packaging/icons/${sz}x${sz}.png \
		${STAGEDIR}${PREFIX}/share/icons/hicolor/${sz}x${sz}/apps/net.fnxlabs.cupo.png
.endfor
	@${MKDIR} ${STAGEDIR}${PREFIX}/share/icons/hicolor/scalable/apps
	${INSTALL_DATA} ${WRKSRC}/desktop/packaging/icons/cupo.svg \
		${STAGEDIR}${PREFIX}/share/icons/hicolor/scalable/apps/net.fnxlabs.cupo.svg
	${INSTALL_DATA} ${WRKSRC}/desktop/packaging/icons/cupo-symbolic.svg \
		${STAGEDIR}${PREFIX}/share/icons/hicolor/scalable/apps/net.fnxlabs.cupo-symbolic.svg

do-install-HYPRLAND-on:
	@${MKDIR} ${STAGEDIR}${DATADIR}/daemonarchy
	${INSTALL_DATA} ${WRKSRC}/desktop/packaging/freebsd/daemonarchy/hyprland-cupo.conf \
		${STAGEDIR}${DATADIR}/daemonarchy/hyprland-cupo.conf

do-install-WAYBAR-on:
	@${MKDIR} ${STAGEDIR}${DATADIR}/daemonarchy
	${INSTALL_DATA} ${WRKSRC}/desktop/packaging/freebsd/daemonarchy/waybar-cupo.jsonc \
		${STAGEDIR}${DATADIR}/daemonarchy/waybar-cupo.jsonc
	${INSTALL_DATA} ${WRKSRC}/desktop/packaging/freebsd/daemonarchy/waybar-cupo.css \
		${STAGEDIR}${DATADIR}/daemonarchy/waybar-cupo.css

.include <bsd.port.mk>
