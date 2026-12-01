# Custom API access for non-Super-Users

By default, Joomla only allows API access to and creates API tokens for Super Users. If you want to use a non-Super-User account with Grafida — a Manager, for example — you will need to follow the guide below to configure your site. All of it must be carried out by a Super User.

> [!CAUTION]
> **FOR SECURITY AND PRIVACY REASONS, YOU MUST ONLY GIVE API ACCESS TO BACKEND USERS**. Frontend users given API access are allowed to read and write data beyond their implied role. At the very least, API users will be able to read **the list of your site's user accounts, with their names, usernames and email addresses**. Moreover, under the default Joomla configuration, even a lowly Author would be able to use the API to create new users. Since not all these issues can be mitigated, Grafida 0.4 and later do not support use with a non-backend Joomla user.

## Allowing backend users to access the API

Super Users can always use the Joomla API and connect to Grafida without any other change. The instructions below only apply to backend users who are not Super Users, e.g. Managers and Administrators.

**Step 1: Create the group.**

1. Log into your site's back-end as a Super User.
1. Go to Users, Groups and create a new user group with the name **API Access (Backend Users)**. Make sure the Group Parent is set to **Public**.

**Step 2: let the group use the API.**

1. Go to System, Setup, Global Configuration.
1. Click the Permissions tab.
1. Click on the “API Access (Backend Users)” user group.
1. Set **Web Services Login** to _Allowed_.
1. Set **Access Web Services** to _Allowed_. This permission only exists on Joomla 5.4.11, 6.2.1 and later; on earlier releases, including every 6.0 and 6.1 release, skip this line.
1. Click on Save & Close.

**Step 3: let the group save custom field values.**

1. In System, Setup, Global Configuration, click on **Articles** in the list of components on the left-hand side.
1. Click the Permissions tab.
1. Click on the “API Access (Backend Users)” user group.
1. Set **Edit Custom Field Value** to _Allowed_.
1. Click on Save & Close.

Without this permission Joomla quietly discards the values your users give an article's custom fields; the article itself still saves.

**Step 4: let Joomla give the group API tokens.**

1. Go to System, Manage, Plugins.
1. Search for the "User - Joomla API Token" plugin.
1. Click on the plugin.
1. In the "Allowed User Groups" section add the "API Access (Backend Users)" user group.
1. Click on Save & Close.

**Step 5: add your users to the group.** Edit each non-Super-User account with backend access that needs Grafida and add it to the “API Access (Backend Users)” user group _in addition to_ its normal user group (e.g. Manager). Joomla combines the permissions of all of a user's groups: the normal group says what the user may do with articles, and “API Access (Backend Users)” says they may do it through the API.

Your users will now be able to log into your site, go to their profile, edit it, and enable (and see) their Joomla! API Token. They can use that token in Grafida.

## Caveats

Make sure the Public user group's permissions are all set to the value "Not Set". If you have set anything to "Denied" your Joomla access control model is broken. Fix it before doing anything else.

Your users will need to edit their account to create a Joomla API Token, and copy it into Grafida.

On Joomla releases older than 5.4.11 and 6.2.1, including every 6.0 and 6.1 release, creating a **new** tag also needs the **Access Administration Interface** permission on Tags, which Managers do not have by default.

Joomla's API does not tell Grafida what your user is allowed to do, so Grafida cannot hide what you may not be able to use. Something Joomla refuses shows up as an Access Denied error toast, and something Joomla quietly ignores simply does not take effect. This does not mean the feature is broken; your permissions do not allow it.

Grafida may not be able to get the Unicode Aliases setting of your site. The value of this setting is by default only available to Super Users. This is not a bug, it's Joomla's security model. Because Grafida cannot ask, it assumes the setting is off — which is Joomla's own default. If this is not the case, tell Grafida: the site's **Site uses Unicode Aliases** setting takes **Yes** and **No** as well as _Automatic_. See [Aliases and transliteration](Aliases-and-transliteration).
