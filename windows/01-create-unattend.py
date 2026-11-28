#!/usr/bin/env python3
"""Write Autounattend.xml to a Windows 11 installer USB."""

import argparse
import getpass
import os
from pathlib import Path
import re
import warnings
import xml.etree.ElementTree as ET


# Match the installer language. Set either name to None to omit it.
USERNAME = "chanj"
DISPLAY_NAME = "Chan"
COMPUTER_NAME = "CHAN-PC"
UI_LANGUAGE = "en-US"
INPUT_LOCALE = "en-US"
SYSTEM_LOCALE = "en-US"
USER_LOCALE = "en-US"
TIME_ZONE = "Eastern Standard Time"

UNATTEND = "urn:schemas-microsoft-com:unattend"
WCM = "http://schemas.microsoft.com/WMIConfig/2002/State"
COMPONENT = {
    "processorArchitecture": "amd64",
    "publicKeyToken": "31bf3856ad364e35",
    "language": "neutral",
    "versionScope": "nonSxS",
}
RESERVED_USERS = {
    "administrator",
    "defaultaccount",
    "defaultuser0",
    "guest",
    "wdagutilityaccount",
}


def add(parent, tag, value=None, **attributes):
    element = ET.SubElement(parent, f"{{{UNATTEND}}}{tag}", attributes)
    element.text = value
    return element


def add_locale(component):
    add(component, "InputLocale", INPUT_LOCALE)
    add(component, "SystemLocale", SYSTEM_LOCALE)
    add(component, "UILanguage", UI_LANGUAGE)
    add(component, "UserLocale", USER_LOCALE)


def build_answer_file(username, password, computer_name, display_name):
    ET.register_namespace("", UNATTEND)
    ET.register_namespace("wcm", WCM)
    answer = ET.Element(f"{{{UNATTEND}}}unattend")

    # Leave disk, edition, and product key selection in Windows Setup.
    setup = add(answer, "settings", **{"pass": "windowsPE"})
    locale = add(setup, "component", name="Microsoft-Windows-International-Core-WinPE", **COMPONENT)
    add(add(locale, "SetupUILanguage"), "UILanguage", UI_LANGUAGE)
    add_locale(locale)

    if computer_name:
        specialize = add(answer, "settings", **{"pass": "specialize"})
        shell = add(specialize, "component", name="Microsoft-Windows-Shell-Setup", **COMPONENT)
        add(shell, "ComputerName", computer_name)

    first_run = add(answer, "settings", **{"pass": "oobeSystem"})
    add_locale(add(first_run, "component", name="Microsoft-Windows-International-Core", **COMPONENT))
    shell = add(first_run, "component", name="Microsoft-Windows-Shell-Setup", **COMPONENT)
    add(shell, "TimeZone", TIME_ZONE)
    oobe = add(shell, "OOBE")
    add(oobe, "HideOnlineAccountScreens", "true")
    add(oobe, "HideWirelessSetupInOOBE", "true")
    add(oobe, "HideOEMRegistrationScreen", "true")

    accounts = add(add(shell, "UserAccounts"), "LocalAccounts")
    account = add(accounts, "LocalAccount", **{f"{{{WCM}}}action": "add"})
    add(account, "Name", username)
    add(account, "Group", "Administrators")
    if display_name:
        add(account, "DisplayName", display_name)
    credential = add(account, "Password")
    add(credential, "Value", password)
    add(credential, "PlainText", "true")

    ET.indent(answer)
    return ET.ElementTree(answer)


def request_password(parser, username):
    try:
        with warnings.catch_warnings():
            warnings.simplefilter("error", getpass.GetPassWarning)
            password = getpass.getpass("Temporary Windows password: ")
            confirmation = getpass.getpass("Repeat the temporary password: ")
    except (getpass.GetPassWarning, EOFError):
        parser.error("use a terminal that can read a password without echoing it")
    if password != confirmation:
        parser.error("the passwords differ")
    if not re.fullmatch(r"[!-~]{16,127}", password):
        parser.error("use 16 to 127 printable US keyboard characters without spaces")
    if username.lower() in password.lower():
        parser.error("the temporary password must not contain the account name")
    return password


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("usb_root", type=Path, help="root of the Windows installer USB")
    parser.add_argument("--user", default=USERNAME, help="local administrator name")
    parser.add_argument("--computer-name", default=COMPUTER_NAME, help="Windows computer name")
    parser.add_argument("--display-name", help="local account display name")
    args = parser.parse_args()

    if not re.fullmatch(r"[A-Za-z][A-Za-z0-9_-]{0,19}", args.user):
        parser.error(
            "use up to 20 letters, digits, underscores or hyphens, "
            "starting with a letter"
        )
    if args.user.lower() in RESERVED_USERS:
        parser.error("choose a name other than a built-in Windows account name")
    if args.computer_name:
        name = args.computer_name
        valid_name = re.fullmatch(r"[A-Za-z0-9](?:[A-Za-z0-9-]{0,13}[A-Za-z0-9])?", name)
        if not valid_name or name.isdigit():
            parser.error("use a computer name of up to 15 letters, digits or interior hyphens")
        if name.lower() == args.user.lower():
            parser.error("the user name and computer name must differ")

    required = ("setup.exe", "sources/boot.wim")
    if not all((args.usb_root / file).is_file() for file in required):
        parser.error("the USB root must contain setup.exe and sources/boot.wim")
    output = args.usb_root / "Autounattend.xml"
    if output.exists():
        parser.error(f"{output} already exists")

    print(f"Writing {output} for local administrator {args.user}.")
    print("The answer file contains the temporary password in readable text.")
    password = request_password(parser, args.user)
    display_name = args.display_name
    if display_name is None and args.user == USERNAME:
        display_name = DISPLAY_NAME
    answer = build_answer_file(args.user, password, args.computer_name, display_name)

    flags = os.O_WRONLY | os.O_CREAT | os.O_EXCL | getattr(os, "O_BINARY", 0)
    try:
        fd = os.open(output, flags, 0o600)
    except OSError as error:
        parser.error(str(error))
    try:
        with os.fdopen(fd, "wb") as stream:
            answer.write(stream, encoding="utf-8", xml_declaration=True)
    except OSError as error:
        try:
            output.unlink()
        except OSError:
            pass
        parser.error(str(error))

    print("After installation, change the temporary password and remove the answer file from the USB.")


if __name__ == "__main__":
    main()
