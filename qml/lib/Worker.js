Qt.include("Mastodon.js")

var debug = false;
var loadImages = true;

// used to dedupe on append/insert - using object for O(1) lookup
var knownIdsSet = {};
var knownIdsCount = 0;
var max_id ;
var since_id;

WorkerScript.onMessage = function(msg) {

    if (debug) console.log("Action > " + msg.action)
    if (debug) console.log("Mode > " + msg.mode)

    msg.params = msg.params || []

    // this is not elegant. it's max_id and ids from MyList
    // we should always get max_id on append
    if (msg.mode === "append" && msg.params[0]) {
        if ( msg.params[0]["name"] === "max_id" ) {
            max_id = msg.params[0]["data"]
        }
    } else if ( msg.mode === "prepend" && msg.params[0]) {

       // prepend could be min_id or since_id
       since_id = msg.params[0]["data"]

    }
    // ids are always the last param - convert array to object for O(1) lookup
    if (msg.params[2]) {
        if ( msg.params[2]["name"] === "ids" ) {
            var idsArray = msg.params[2]["data"]
            knownIdsSet = {}
            for (var k = 0; k < idsArray.length; k++) {
                knownIdsSet[idsArray[k]] = true
            }
            knownIdsCount = idsArray.length
            msg.params.pop()
        }
    }

    /** order notifications in ASC order */
    function orderNotifications(items){
        for (var i = items.length-1; i > 0; i--) {
            //if (items[i].id > 0 ) //msg.conf.notificationLastID)
            if (items[i].id > msg.conf.notificationLastID)
                WorkerScript.sendMessage({ 'fireNotification': true, "data": items[i]})
        }
    }

    var account = msg.conf && msg.conf.accounts ? msg.conf.accounts[msg.conf.activeAccount] : undefined

    /** Logged-in status */
    if (!account || !account.login) {
        //console.log("Not loggedin")
        return;
    }

    /** Load images */
    if (typeof msg.conf['loadImages'] !== "undefined")
        loadImages = msg.conf['loadImages']


    /* init API statuses */

    var API = mastodonAPI({ instance: account.instance, api_user_token: account.api_user_token});

    /*
    * HEAD call for some actions
    * we have to retrieve the Link header
    * this falls through and continues for GET
    */

    if (msg.action === "bookmarks" ||
            //( msg.action === "timelines/home" && msg.mode === "append") ||
            ( msg.action.indexOf("timelines/tag/") !== -1 ) ){
        API.getLink(msg.action, msg.params, function(data) {
            if (debug) console.log(JSON.stringify(data))
            WorkerScript.sendMessage({ 'LinkHeader': data })
        });
    }

    /** DELETE statuses */

    if (msg.method === "DELETE"){
        API.delete(msg.action, function(data, status) {
            WorkerScript.sendMessage({
                'action': msg.action,
                'method': 'DELETE',
                'success': status === 200,
                'data': data
            });
        });
        return;
    }

    /** PUT statuses (edit) */

    if (msg.method === "PUT"){
        API.put(msg.action, msg.params, function(data, status) {
            WorkerScript.sendMessage({
                'action': msg.action,
                'method': 'PUT',
                'success': status === 200,
                'data': data
            });
        });
        return;
    }

    /** POST: follow / unfollow hashtag (Mastodon 4.0+) */

    var tagFollowMatch = (msg.method === "POST" && msg.action)
                         ? msg.action.match(/^tags\/(.+)\/(un)?follow$/) : null
    if (tagFollowMatch) {
        API.post(msg.action, function(data, status) {
            WorkerScript.sendMessage({
                'action': msg.action,
                'method': 'POST',
                'success': status === 200,
                'status': status,
                'tag': tagFollowMatch[1],
                'followed': status === 200 && tagFollowMatch[2] === undefined
            });
        });
        return;
    }

    /** GET: single tag, includes the follow state of the current account */

    var singleTagMatch = msg.action ? msg.action.match(/^tags\/([^\/]+)$/) : null
    if (singleTagMatch && (!msg.method || msg.method === "GET")) {
        API.get(msg.action, function(data, status) {
            WorkerScript.sendMessage({
                'action': msg.action,
                'success': status === 200,
                'status': status,
                'tag': singleTagMatch[1],
                'following': data ? data.following === true : false
            });
        }, function(status) {
            WorkerScript.sendMessage({
                'action': msg.action,
                'success': false,
                'status': status
            });
        });
        return;
    }

    /** POST: create a list (POST /api/v1/lists) */

    if (msg.method === "POST" && msg.action === "lists") {
        API.post(msg.action, msg.params, function(data, status) {
            WorkerScript.sendMessage({
                'action': msg.action,
                'method': 'POST',
                'success': status === 200,
                'status': status,
                'data': data
            });
        }, function(status) {
            WorkerScript.sendMessage({
                'action': msg.action,
                'method': 'POST',
                'success': false,
                'status': status
            });
        });
        return;
    }

    /** POST statuses */

    if (msg.method === "POST"){
        API.post(msg.action, msg.params, function(data) {
          // This is the wrong order? need to revisit this
          // Accounts added to a list: tell the members page so it can reload
            if (msg.mode === "addListMembers") {
                WorkerScript.sendMessage({ 'action': msg.action, 'mode': msg.mode, 'success': true, 'count': msg.count || 0 })
                return
            }
            if (msg.bgAction){
            } else if (msg.action === "statuses") {
                // status posted
                if(msg.model){
                    var item = parseToot(data);
                    msg.model.append(item)
                    msg.model.sync();
                }
            } else {
                for (var i in data) {
                    if (data.hasOwnProperty(i)) {
                        WorkerScript.sendMessage({ 'action': msg.action, 'success': true,  key: i, "data": data[i]})
                    }
                }
            }
        });
        return;
    }

    API.get(msg.action, msg.params, function(data) {

        if (msg.action === "accounts/verify_credentials") {
            WorkerScript.sendMessage({action: msg.action, success: true, data: parseAccounts({}, '', data)})
            return
        }
        // Followed hashtags (Mastodon 4.0+): replace the list with the tags
        // the user follows, sorted by name, with their use in the past week
        if (msg.action === "followed_tags") {
            var tags = Array.isArray(data) ? data.slice() : []
            tags.sort(function(a, b) {
                return a.name.toLowerCase().localeCompare(b.name.toLowerCase())
            })
            if (msg.model) {
                msg.model.clear()
                for (var t = 0; t < tags.length; t++) {
                    var uses = 0
                    var history = tags[t].history || []
                    for (var h = 0; h < history.length; h++)
                        uses += parseInt(history[h].uses, 10) || 0
                    msg.model.append({ id: tags[t].name, tag_name: tags[t].name, tag_url: tags[t].url || "", tag_uses: uses })
                }
                msg.model.sync()
            }
            WorkerScript.sendMessage({ 'action': msg.action, 'success': true, 'itemsCount': tags.length })
            return
        }

        // Handle requests for lists NOOP
        if (msg.action === "v1/lists" && msg.mode === "list" ) {

        }
        // The user's lists, sorted by title. The number of accounts in each
        // list comes afterwards, one message per list ("listMembers")
        if (msg.action === "lists" && msg.mode === "followedLists") {

            var lists = Array.isArray(data) ? data.slice() : []
            lists.sort(function(a, b) {
                return a.title.toLowerCase().localeCompare( b.title.toLowerCase() )
            })

            if (msg.model) {
                msg.model.clear()
                for (var l = 0; l < lists.length; l++) {
                    msg.model.append({
                      id: String(lists[l].id),
                      list_id: String(lists[l].id),
                      list_title: lists[l].title || "", list_members: -1
                    })
                }
                msg.model.sync()
            }
            // premature return?
            WorkerScript.sendMessage({ 'action': msg.action, 'mode': msg.mode, 'success': true, 'itemsCount': lists.length })

            if (!msg.skipCounts) lists.forEach(function(list) {
                // limit=0 gives all accounts in the list without paging
                API.get("lists/" + list.id + "/accounts", [{ "name": "limit", "data": 0 }],
                  function(accounts) {
                    WorkerScript.sendMessage(
                      { 'action': msg.action, 
                        'mode': "listMembers", 
                        'listId': String(list.id),
                        'count': Array.isArray(accounts) ? accounts.length : 0 }
                    )
                  }
                )
            })
            return
        }
        // Relationships to accounts (e.g. search results): whether the user follows them
        if (msg.mode === "relationships") {
            var following = []
            var rels = Array.isArray(data) ? data : []
            for (var ri = 0; ri < rels.length; ri++) {
                if (rels[ri] && rels[ri].following) {
                  following.push(String(rels[ri].id))
                }
            }
            WorkerScript.sendMessage({ 'action': msg.action, 'mode': msg.mode, 'success': true, 'following': following })
            return
        }
        // The user's lists that one account is in (GET accounts/:id/lists)
        if (msg.mode === "accountLists") {
            var inLists = []
            var al = Array.isArray(data) ? data : []
            for (var ai = 0; ai < al.length; ai++){
              inLists.push(String(al[ai].id))
            }
            WorkerScript.sendMessage({ 'action': msg.action, 'mode': msg.mode, 'success': true, 'listIds': inLists })
            return
        }
        // The accounts in one list, with the date of each account's latest toot
        if (msg.mode === "listMemberAccounts") {
            var members = Array.isArray(data) ? data : []
            if (msg.model) {
                msg.model.clear()
                for (var mi = 0; mi < members.length; mi++) {
                    var member = parseAccounts({}, '', members[mi])
                    member['id'] = member['account_id']
                    member['account_last_status_at'] = members[mi].last_status_at || ""
                    msg.model.append(member)
                }
                msg.model.sync()
            }
            WorkerScript.sendMessage({ 'action': msg.action, 'mode': msg.mode, 'success': true, 'itemsCount': members.length })
            return
        }
        // Handle v2/search for URL resolution from external sources
        if (msg.action === "v2/search" && msg.mode === "resolveUrl") {
            if (debug) console.log("URL resolution search result")
            var statuses = []
            if (data && data.statuses && data.statuses.length > 0) {
                for (var si = 0; si < data.statuses.length; si++) {
                    var statusItem = parseToot(data.statuses[si])
                    statusItem['id'] = statusItem['status_id']
                    statuses.push(statusItem)
                }
            }
            WorkerScript.sendMessage({
                'action': msg.action,
                'mode': msg.mode,
                'statuses': statuses,
                'originalUrl': msg.originalUrl
            })
            return
        }

        // Handle single status fetch (statuses/:id without /context, /source, etc.)
        var singleStatusMatch = msg.action.match(/^statuses\/(\d+)$/)
        if (singleStatusMatch && data && data.id) {
            if (debug) console.log("Single status fetch: " + data.id)
            var item = parseToot(data)
            item['id'] = item['status_id']
            if (typeof item['attachments'] === "undefined")
                item['attachments'] = []
            knownIdsSet = {}
            knownIdsSet[item['id']] = true
            if (msg.model) {
                addDataToModel(msg.model, msg.mode || "append", [item])
            }
            WorkerScript.sendMessage({ 'updatedAll': true, 'itemsCount': 1, 'mode': msg.mode })
            return
        }

        var items = [];
        // Debug: log API response size
        if (debug) console.log("API response for " + msg.action + ": " + (Array.isArray(data) ? data.length + " items" : typeof data))

        for (var i in data) {
            var item;
            if (data.hasOwnProperty(i)) {
                if(msg.action === "accounts/search") {
                    item = parseAccounts({}, "", data[i]);
                    //console.log(JSON.stringify(data[i]))
                    if (debug) console.log("has own data")

                    items.push(item)

                } else if(msg.action === "notifications") {
                    // notification
                    if (debug) console.log("Get notification list")
                    item = parseNotification(data[i]);
                    items.push(item);

                } else if(msg.action.indexOf("statuses") >-1 && msg.action.indexOf("context") >-1 && i === "ancestors") {
                    // status ancestors toots - conversation
                    if (debug) console.log("ancestors: " + (data[i] ? data[i].length : 0))
                    knownIdsSet = {};
                    if (data[i] && data[i].length > 0) {
                        for (var j = 0; j < data[i].length; j++) {
                            if (data[i][j]) {
                                item = parseToot(data[i][j]);
                                item['id'] = item['status_id'];
                                //knownIdsSet[item['id']] = true
                                if (typeof item['attachments'] === "undefined")
                                    item['attachments'] = [];
                                items.push(item);
                            }
                        }
                        addDataToModel(msg.model, "prepend", items);
                        items = [];
                    }
                } else if(msg.action.indexOf("statuses") >-1 && msg.action.indexOf("context") >-1 && i === "descendants") {
                    // status descendants toots - conversation
                    if (debug) console.log("descendants: " + (data[i] ? data[i].length : 0))
                    knownIdsSet = {};
                    if (data[i] && data[i].length > 0) {
                        for (var j = 0; j < data[i].length; j++) {
                            if (data[i][j]) {
                                item = parseToot(data[i][j]);
                                item['id'] = item['status_id'];
                                knownIdsSet[item['id']] = true
                                if (typeof item['attachments'] === "undefined")
                                    item['attachments'] = [];
                                items.push(item);
                            }
                        }
                        addDataToModel(msg.model, "append", items);
                        items = [];
                    }

                } else if (data[i] && typeof data[i] === 'object' && data[i].hasOwnProperty("content")){
                    //console.log("Get Toot")
                    item = parseToot(data[i]);
                    // Use timeline_id for pagination (preserves correct ID for reblogs)
                    item['id'] = item['timeline_id']
                    items.push(item);
                    if (items.length <= 3 && debug) console.log("Parsed toot id: " + item['id'])


                } else {
                    WorkerScript.sendMessage({ 'action': msg.action, 'success': true,  key: i, "data": data[i] })
                }
            }
        }

        if(msg.model && items.length) {
            addDataToModel(msg.model, msg.mode, items)
        } else {
	   // for some reason, home chokes.
            if (debug) console.log( "items.length = " + items.length)
        }

        if(msg.action === "notifications")
            orderNotifications(items)

        if (debug) console.log("Get em all?")

        WorkerScript.sendMessage({ 'updatedAll': true, 'itemsCount': items.length, 'mode': msg.mode})

    }, function(status) {
        // error handler (we should probably handle other kinds of errors here as well)
        // important: a status can be null here if JSON parse fails, or 0 if a network error occured
        // we should only handle such errors when really required

        // Pixelfed returns an HTML page when creditionals are incorrect
        if (msg.action === 'accounts/verify_credentials' && (status >= 400 && status <= 499 || typeof status == 'undefined'))
            WorkerScript.sendMessage({action: msg.action, success: false})
        // Followed hashtags: a server older than Mastodon 4.0 answers 404
        if (msg.action === "followed_tags")
            WorkerScript.sendMessage({ 'action': msg.action, 'success': false, 'status': status })
        // Lists and list members: tell the page that loading failed
        if ((msg.action === "lists" && msg.mode === "followedLists") || msg.mode === "listMemberAccounts"
                || msg.mode === "accountLists")
            WorkerScript.sendMessage({ 'action': msg.action, 'mode': msg.mode, 'success': false, 'status': status })
    })
}

//WorkerScript.sendMessage({ 'notifyNewItems': length - i })

function addDataToModel (model, mode, items) {

    var length = items.length;
    var i
    var addedCount = 0

    if (debug) console.log("addDataToModel: " + length + " items, mode=" + mode + ", knownIds=" + knownIdsCount)

    if (mode === "append") {
        for(i = 0; i <= length-1; i++) {
           // O(1) lookup using object instead of O(n) indexOf
           if (!knownIdsSet[items[i]["id"]]) {
                model.append(items[i])
                addedCount++
           } else {
               if (debug) console.log("Skipped (known): " + items[i]["id"] )
          }
       }
       if (debug) console.log("Added " + addedCount + " of " + length + " items")
       // search does not use ids
       if (knownIdsCount < 1) model.append(items)

    } else if (mode === "prepend") {
        for(i = length-1; i >= 0 ; i--) {
            // O(1) lookup using object instead of O(n) indexOf
            if (!knownIdsSet[items[i]["id"]]) {
                model.insert(0,items[i])
            }
        }
    }
    model.sync()
}

function findDuplicate(arr,val) {
        for(var i=0; i < arr.length; i++){
            if( arr.indexOf(val) === -1 )  {
               return true;
            }
        }
        return false;
}

/* Function: Get Account Data */
function parseAccounts(collection, prefix, data) {

    var res = collection;
    // Base attributes
    res[prefix + 'account_id'] = data["id"]
    res[prefix + 'account_username'] = data["username"]
    res[prefix + 'account_acct'] = data["acct"]
    res[prefix + 'account_url'] = data["url"]
    // Display attributes
    res[prefix + 'account_display_name'] = data["display_name"]
    res[prefix + 'account_note'] = data["note"]
    res[prefix + 'account_avatar'] = data["avatar"]
    res[prefix + 'account_header'] = data["header"]
    res[prefix + 'account_locked'] = data["locked"]
    //res[prefix + 'account_emojis'] = data["emojis"]
    res[prefix + 'account_discoverable'] = data["discoverable"]
    // Statistical attributes
    res[prefix + 'account_created_at'] = data["created_at"]
    res[prefix + 'account_statuses_count'] = data["statuses_count"]
    res[prefix + 'account_followers_count'] = data["followers_count"]
    res[prefix + 'account_following_count'] = data["following_count"]
    // Optional attributes
    //res[prefix + 'account_fields'] = data["fields"]
    res[prefix + 'account_bot'] = data["bot"]
    res[prefix + 'account_group'] = data["group"]

    //console.log(JSON.stringify(res))
    return (res);
}

/** Function: Get Notification Data */
function parseNotification(data){
    //if (debug) console.log(JSON.stringify(data));
    var item = {
        id: data.id,
        type: data.type,
        attachments: []
    };
    if (debug) console.log("type:" + JSON.stringify(data.type));
    switch (item['type']){

    case "mention":
        if (!data.status) {
            break;
        }
        item = parseToot(data.status)
        item['typeIcon'] = "image://theme/icon-s-alarm"
        item['type'] = "mention"
        break;

    case "poll":
        if (!data.status) {
            break;
        }
        item = parseToot(data.status)
        item = parseAccounts(item, "reblog_", data["account"])
        item = parseAccounts(item, "", data["status"]["account"])
        item['status_reblog'] = true
        item['type'] = "poll"
        item['typeIcon'] = "image://theme/icon-s-retweet"
        break;

    case "reblog":
        if (!data.status) {
            break;
        }
        item = parseToot(data.status)
        item = parseAccounts(item, "reblog_", data["account"])
        item = parseAccounts(item, "", data["status"]["account"])
        item['status_reblog'] = true
        item['type'] = "reblog"
        item['typeIcon'] = "image://theme/icon-s-retweet"
        break;

    case "favourite":
        if (!data.status) {
            break;
        }
        item = parseToot(data.status)
        item = parseAccounts(item, "reblog_", data["account"])
        item = parseAccounts(item, "", data["status"]["account"])
        item['status_reblog'] = true
        item['type'] = "favourite"
        item['typeIcon'] = "image://theme/icon-s-favorite"
        break;

    case "follow":
        item['type'] = "follow";
        item = parseAccounts(item, "", data["account"])
        item = parseAccounts(item, "reblog_", data["account"])
        //item['content'] = data['account']['note']
        item['typeIcon'] = "../../images/icon-s-follow.svg"
        //item['attachments'] = []
        break;

    default:
        if (!data.status) {
            break;
        }
        item = parseToot(data.status)
        item['typeIcon'] = "image://theme/icon-s-sailfish"
        break;
    }

    item['id'] = data.id
    item['created_at'] =  new Date(data.created_at)
    item['section'] =  getDate(data["created_at"])
    return item;
}

/** Function: */
function collect() {
    var ret = {};
    var len = arguments.length;
    for (var i=0; i<len; i++) {
        for (p in arguments[i]) {
            if (arguments[i].hasOwnProperty(p)) {
                ret[p] = arguments[i][p];
            }
        }
    }
    return ret;
}

/** Function: Get Status date */
function getDate(dateStr) {
    var ts = new Date(dateStr);
    return new Date(ts.getFullYear(), ts.getMonth(), ts.getDate(), 0, 0, 0)
}

/**
 * Check if a URL is a Mastodon/ActivityPub status URL
 * Used to suppress link previews for posts that should open in-app
 */
function isMastodonStatusUrl(url) {
    if (!url || typeof url !== "string") return false
    if (!url.match(/^https?:\/\//i)) return false

    // Normalize: remove trailing slashes
    var normalized = url.replace(/\/+$/, '')
    var parts = normalized.split("/")

    // Need at least: https: / "" / instance / path
    if (parts.length < 4) return false

    var pathPart1 = parts[3]
    var pathPart2 = parts.length > 4 ? parts[4] : null
    var pathPart3 = parts.length > 5 ? parts[5] : null
    var pathPart4 = parts.length > 6 ? parts[6] : null

    // Pattern: /@username/123456789 (length 5, starts with @, numeric ID)
    if (parts.length === 5 && pathPart1 && pathPart1[0] === "@" && /^\d+$/.test(pathPart2)) {
      if (debug) console.log("is user post");
        return true
    }

    // Pattern: /users/username/statuses/123456789 (length 7)
    if (parts.length === 7 && pathPart1 === "users" && pathPart3 === "statuses" && /^\d+$/.test(pathPart4)) {
      if (debug) console.log("is user post");
        return true
    }

    return false
}



/** Function: Get Status data */
function parseToot (data) {
    var i = 0;
    var item = {};

    item['type'] = "toot"
    item['highlight'] = false
    item['status_id'] = data["id"]
    // timeline_id preserves the original entry ID for pagination (important for reblogs)
    item['timeline_id'] = data["id"]
    item['status_created_at'] = item['created_at'] = new Date(data["created_at"])
    item['status_sensitive'] = data["sensitive"]
    item['status_spoiler_text'] = data["spoiler_text"]
    item['status_visibility'] = data["visibility"]
    item['status_language'] = data["language"]
    item['status_uri'] = data["uri"]
    item['status_url'] = data["url"]
    item['status_replies_count'] = data["replies_count"]
    item['status_reblogs_count'] = data["reblogs_count"]
    item['status_favourites_count'] = data["favourites_count"]
    item['status_favourited'] = data["favourited"]
    item['status_reblogged'] = data["reblogged"]
    item['status_bookmarked'] = data["bookmarked"]
    item['content'] = data["content"]
    item['attachments'] = data['media_attachments']
    item['status_in_reply_to_id'] = data["in_reply_to_id"]
    item['status_in_reply_to_account_id'] = data["in_reply_to_account_id"]
    item['status_reblog'] = data["reblog"] ? true : false
    item['section'] = getDate(data["created_at"])

    /** If Toot is a Reblog */
    if(item['status_reblog']) {
        item['type'] = "reblog";
        item['typeIcon'] = "image://theme/icon-s-retweet"
        item['status_id'] = data["reblog"]["id"]
        item['status_sensitive'] = data["reblog"]["sensitive"]
        item['status_spoiler_text'] = data["reblog"]["spoiler_text"]
        item['status_replies_count'] = data["reblog"]["replies_count"]
        item['status_reblogs_count'] = data["reblog"]["reblogs_count"]
        item['status_favourites_count'] = data["reblog"]["favourites_count"]
        item['content'] = data["reblog"]["content"]
        item = parseAccounts(item, "", data['reblog']["account"])
        item = parseAccounts(item, "reblog_", data["account"])
    } else {
        item = parseAccounts(item, "", data["account"])
    }

    /** Parse mentions for reply functionality */
    var mentionsData = item['status_reblog'] ? data["reblog"]["mentions"] : data["mentions"]
    if (mentionsData && mentionsData.length > 0) {
        var mentionAccts = []
        for (var m = 0; m < mentionsData.length; m++) {
            if (mentionsData[m]["acct"]) {
                mentionAccts.push(mentionsData[m]["acct"])
            }
        }
        item['status_mentions'] = mentionAccts.join(',')
    } else {
        item['status_mentions'] = ''
    }

    /** Link Preview Card */
    var cardData = item['status_reblog'] ? data["reblog"]["card"] : data["card"]
    if (cardData) {
        if (debug) console.log(JSON.stringify((cardData)))
        var cardUrl = cardData["url"] || ''
        // Don't show link preview for Mastodon post URLs - they should open in-app
        //if (cardUrl && isMastodonStatusUrl(cardUrl)) {
        // then again, this does not always work
        if (cardUrl) {
            if (debug) console.log("Suppressing card for Mastodon URL: " + cardUrl)
            //item['card_url'] = ''
            item['card_url'] = cardUrl
            item['card_title'] = cardData["title"] || ''
            item['card_description'] = cardData["description"] || ''
            item['card_image'] = cardData["image"] || ''
            item['card_type'] = cardData["type"] || 'link'
            item['card_provider'] = cardData["provider_name"] || ''
        }
    } else {
        item['card_url'] = ''
    }

    /** Quote Post (Quote Boost) */
    // Mastodon 4.4+ uses quote.quoted_status structure
    var quoteWrapper = item['status_reblog'] ? data["reblog"]["quote"] : data["quote"]
    // States where quoted_status is available: accepted, blocked_account, blocked_domain, muted_account
    var validQuoteStates = ["accepted", "blocked_account", "blocked_domain", "muted_account"]
    if (quoteWrapper && quoteWrapper["quoted_status"] && validQuoteStates.indexOf(quoteWrapper["state"]) !== -1) {
        var quoteData = quoteWrapper["quoted_status"]
        item['quote_id'] = quoteData["id"] || ''
        item['quote_content'] = quoteData["content"] || ''
        item['quote_url'] = quoteData["url"] || ''
        item['quote_created_at'] = quoteData["created_at"] ? new Date(quoteData["created_at"]) : null
        item['quote_status_id'] = quoteData["id"] || ''
        if (quoteData["account"]) {
            item['quote_account_display_name'] = quoteData["account"]["display_name"] || ''
            item['quote_account_acct'] = quoteData["account"]["acct"] || ''
            item['quote_account_avatar'] = quoteData["account"]["avatar"] || ''
            item['quote_account_id'] = quoteData["account"]["id"] || ''
        }
        if (debug) console.log("Quote found: " + item['quote_id'] + " state: " + quoteWrapper["state"])
    } else {
        item['quote_id'] = ''
        if (quoteWrapper) {
            if (debug) console.log("Quote wrapper exists but state is: " + quoteWrapper["state"])
        }
    }

    /** Replace HTML content in Toots - single regex pass for performance */
    item['content'] = item['content'].replace(
        /<\/span><span class="invisible">|<span class="invisible">|<\/span><span class="ellipsis">|class=""/g,
        ''
    );

    /** Remove "RE:" quote link prefix when we have a proper quote */
    if (item['quote_id'] && item['quote_id'].length > 0) {
        // Remove the "RE: <link>" paragraph that Mastodon adds as fallback
        // Pattern: <p>RE: <a href="...">...</a></p> at the start
        item['content'] = item['content'].replace(/^<p>RE:\s*<a[^>]*>.*?<\/a><\/p>\s*/i, '');
        // Also handle if it's at the end
        item['content'] = item['content'].replace(/\s*<p>RE:\s*<a[^>]*>.*?<\/a><\/p>$/i, '');

        // Also remove the quote URL link from content since we show the embedded quote
        /*if (item['quote_url'] && item['quote_url'].length > 0) {
            var escapedQuoteUrl = item['quote_url'].replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
            var quoteUrlPattern = new RegExp('<a[^>]*href="' + escapedQuoteUrl + '"[^>]*>.*?</a>', 'gi');
            item['content'] = item['content'].replace(quoteUrlPattern, '');
        }*/
    }

    /** Remove card URL from content when link preview is shown */
    if (item['card_url'] && item['card_url'].length > 0) {
        // Escape special regex characters in the URL
        //var escapedUrl = item['card_url'].replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
        // Remove the <a> tag containing this URL
        //var urlPattern = new RegExp('<a[^>]*href="' + escapedUrl + '"[^>]*>.*?</a>', 'gi');
        // this can lead to 'no content' if a card is not rendered
        //item['content'] = item['content'].replace(urlPattern, '');
    }

    /** Final cleanup: remove empty paragraphs and trim */
    item['content'] = item['content'].replace(/<p>\s*<\/p>/g, '').trim();

    /** Poll data - store all in JSON for reliable ListModel sync */
    var pollData = item['status_reblog'] ? data["reblog"]["poll"] : data["poll"]
    if (pollData) {
        var optionsArray = []
        if (pollData["options"]) {
            for (var p = 0; p < pollData["options"].length && p < 10; p++) {
                optionsArray.push({
                    title: pollData["options"][p]["title"] || '',
                    votes: pollData["options"][p]["votes_count"] || 0
                })
            }
        }
        // Store all poll data in single JSON string for reliable sync
        item['poll_json'] = JSON.stringify({
            id: pollData["id"] || '',
            expires_at: pollData["expires_at"] || null,
            expired: pollData["expired"] || false,
            multiple: pollData["multiple"] || false,
            votes_count: pollData["votes_count"] || 0,
            voters_count: pollData["voters_count"] || 0,
            voted: pollData["voted"] || false,
            own_votes: pollData["own_votes"] || [],
            options: optionsArray
        })
        if (debug) console.log("Poll found: " + pollData["id"] + " options: " + optionsArray.length + " voted: " + pollData["voted"])
    } else {
        item['poll_json'] = ''
    }

    /** Media attachements in Toots */

    item['attachments'] = [];
    for(i = 0; i < data['media_attachments'].length; i++) {
        var attachments = data['media_attachments'][i];
        item['content'] = item['content'].replaceAll(attachments['text_url'], '')
        var tmp = {
            id: attachments['id'],
            type: attachments['type'],
            url: attachments['remote_url'] && typeof attachments['remote_url'] == "string" ? attachments['remote_url'] : attachments['url'] ,
            preview_url: loadImages ? attachments['preview_url'] : '',
            description: attachments['description'] || ''
        }
        item['attachments'].push(tmp)
        if (debug) console.log("attachment");
        if (debug) console.log(attachments['remote_url']);
    }

    // Media attachements in Reblogs
    if(item['status_reblog']) {
        for(i = 0; i < data['reblog']['media_attachments'].length ; i++) {
            var attachments = data['reblog']['media_attachments'][i];
            item['content'] = item['content'].replaceAll(attachments['text_url'], '')
            var tmp = {
                id: attachments['id'],
                type: attachments['type'],
                url: attachments['remote_url'] && typeof attachments['remote_url'] == "string" ? attachments['remote_url'] : attachments['url'],
                preview_url: loadImages ? attachments['preview_url'] : '',
                description: attachments['description'] || ''
            }
            item['attachments'].push(tmp)
        if (debug) console.log("attachment");
        if (debug) console.log(attachments['remote_url']);
        }
    }

    return addEmojis(item, data);
}

/** Function: Display custom Emojis in Toots - batched for performance */
function addEmojis(item, data) {
    // Collect all emojis from both main and reblog data
    var allEmojis = data["emojis"] || [];
    if (data["reblog"] && data["reblog"]["emojis"]) {
        allEmojis = allEmojis.concat(data["reblog"]["emojis"]);
    }

    if (allEmojis.length === 0) {
        return item;
    }

    // Build emoji lookup map
    var emojiMap = {};
    for (var i = 0; i < allEmojis.length; i++) {
        var emoji = allEmojis[i];
        emojiMap[emoji.shortcode] = emoji.static_url;
    }

    // Build single regex matching all shortcodes
    var shortcodes = Object.keys(emojiMap);
    // Escape special regex characters in shortcodes
    var escapedShortcodes = shortcodes.map(function(sc) {
        return sc.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
    });
    var pattern = new RegExp(':(' + escapedShortcodes.join('|') + '):', 'g');

    // Single pass replacement
    item['content'] = item['content'].replace(pattern, function(match, shortcode) {
        return '<img src="' + emojiMap[shortcode] + '" align="top" width="50" height="50">';
    });

    return item;
}
