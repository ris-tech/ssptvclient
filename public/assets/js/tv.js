//const { time } = require("console");
function latinToCyrillic(latinStr) {
    var map = {
        'LJ': 'Љ', 'Lj': 'Љ', 'lj': 'љ',
        'NJ': 'Њ', 'Nj': 'Њ', 'nj': 'њ',
        'DŽ': 'Џ', 'Dž': 'Џ', 'dž': 'џ',
        'A': 'А', 'a': 'а', 'B': 'Б', 'b': 'б', 'V': 'В', 'v': 'в',
        'G': 'Г', 'g': 'г', 'D': 'Д', 'd': 'д', 'Đ': 'Ђ', 'đ': 'ђ',
        'E': 'Е', 'e': 'е', 'Ž': 'Ж', 'ž': 'ж', 'Z': 'З', 'z': 'з',
        'I': 'И', 'i': 'и', 'J': 'Ј', 'j': 'ј', 'K': 'К', 'k': 'к',
        'L': 'Л', 'l': 'л', 'M': 'М', 'm': 'м', 'N': 'Н', 'n': 'н',
        'O': 'О', 'o': 'о', 'P': 'П', 'p': 'п', 'R': 'Р', 'r': 'р',
        'S': 'С', 's': 'с', 'T': 'Т', 't': 'т', 'Ć': 'Ћ', 'ć': 'ћ',
        'U': 'У', 'u': 'у', 'F': 'Ф', 'f': 'ф', 'H': 'Х', 'h': 'х',
        'C': 'Ц', 'c': 'ц', 'Č': 'Ч', 'č': 'ч', 'Š': 'Ш', 'š': 'ш'
    };

    return String(latinStr).replace(/LJ|Lj|lj|NJ|Nj|nj|DŽ|Dž|dž|[A-Za-zŽžĐđĆćČčŠš]/g, function (ch) {
        return map[ch] || ch;
    });
}

$(document).ready(function () {
    
    $.ajaxSetup({
        headers: {
            'X-CSRF-TOKEN': window.csrf_token
        }
    });

    // Pending page has no TV slide data.
    if (typeof window.getCurrentSlide === 'undefined' || typeof window.slideIds === 'undefined') {
        return;
    }

    //console.log('Lokacija: '+window.tvLocationId);
    let  request = $.ajax({
        url: window.getWeatherData,
        method: 'POST',
        data: {locationId: window.tvLocationId},
        crossDomain: true,
        dataType: 'json',
        success: function(result){   
            if (result == null || typeof result.vremetext === "undefined") {
                $('.weather-desc').html(latinToCyrillic('Нема података'));
            } else {
                $('.weather-desc').html(latinToCyrillic(result.vremetext));  
                $('.weather-degreece').html(result.stepeni+' C°');  
                $('.weather-icon').html('<img src="'+window.weatherIconPath+'/'+result.icon+'">');      
                $('.weather-place').html(latinToCyrillic(window.tvLocationName));
            }
        }
    });

    setTimeout(() => {
        $('.updateBar').fadeOut();
    }, 3000);

    function getWeather() {
        let  request = $.ajax({
            url: window.getWeatherData,
            method: 'POST',
            data: {locationId: window.tvLocationId},
            crossDomain: true,
            dataType: 'json',
            success: function(result){   
                if (result == null || typeof result.vremetext === "undefined") {
                    $('.weather-desc').html(latinToCyrillic('Нема података'));
                } else {
                    $('.weather-desc').html(latinToCyrillic(result.vremetext));  
                    $('.weather-degreece').html(result.stepeni+' C°');  
                    $('.weather-icon').html('<img src="'+window.weatherIconPath+'/'+result.icon+'">');      
                    $('.weather-place').html(latinToCyrillic(window.tvLocationName));
                }
            }
        });
        setTimeout(() => {
            getWeather();
        }, 3600000);
    }

    

    getWeather();

    let slides = $('.mySlidesContainer');
    
    let slideImages = [];
    let cntSlides = slides.length;
    let cntSlidesArr = cntSlides-1;
    
    let currentImage = 0;
    let cntSlideImagesArr = 0;
    let currSlideNo = 99;
    let crrSlide = 0;
    
    //console.log('slideIds: '+slideIds);
    const slideArr = slideIds.split('|');
    const slideArrCnt = slideArr.length;
    //console.log('slideArrCnt: '+slideArrCnt);
    //console.log(slideArr);

    function isInternetConnected(){
        if(navigator.onLine) {
            $('.onlinebar').removeClass('bg-danger');
            $('.onlinebar').addClass('bg-success');
        } else { 
            $('.onlinebar').removeClass('bg-success');
            $('.onlinebar').addClass('bg-danger'); 
        }
        setTimeout(() => {
            isInternetConnected();
        }, 1000);
    }

    let currentlyInMaintenance = false;
    let reloadingForUpdate = false;

    function reloadWithoutCache(){
        if(reloadingForUpdate) return;
        reloadingForUpdate = true;
        const url = new URL(window.location.href);
        url.searchParams.set('_u', Date.now());
        window.location.replace(url.toString());
    }

    function chkMaintenance(){
        if(navigator.onLine) {
            $.ajax({
                url: window.maintenanceUrl,
                method: 'GET',
                dataType: 'json',
                success: function(result){
                    const inMaint = (result && result.maintenance === true);
                    const versionChanged = !!(result && result.version && window.appVersion && result.version !== window.appVersion);

                    if(inMaint) {
                        if(!currentlyInMaintenance) {
                            currentlyInMaintenance = true;
                            $('.maintenanceOverlay').fadeIn(200);
                        }
                    } else if(currentlyInMaintenance || versionChanged) {
                        // Update beendet (oder neue Version) → Overlay zeigen, dann ohne Cache neu laden
                        if(!currentlyInMaintenance) {
                            currentlyInMaintenance = true;
                            $('.maintenanceOverlay').fadeIn(200);
                        }
                        setTimeout(reloadWithoutCache, 1200);
                    }
                }
            });
        }
        if(!reloadingForUpdate) {
            setTimeout(() => {
                chkMaintenance();
            }, 5000);
        }
    }

    function chkNewData(){
        if(navigator.onLine && !currentlyInMaintenance) {
            $.ajaxSetup({
                headers: {
                    'X-CSRF-TOKEN': window.csrf_token
                }
            });
            let req = $.ajax({
                url: window.getNewData,
                method: 'GET',
                data: {},
                crossDomain: true,
                async: true,
                dataType: 'json',
                success: function(result){  
                    console.log(result);
                    if(result.status == 'yes') {
                        window.location = window.location;
                    }
                }
            });
        }
        
        setTimeout(() => {
            chkNewData();
        }, 60000);
    }

    chkNewData();
    chkMaintenance();
    isInternetConnected();


    startSlideShow(crrSlide);
    function getTime() {
        var now = new Date(Date.now());
        var formDate = (now.getDate() < 10 ? "0" : "") +
            now.getDate() +
            "." +
            ((now.getMonth()+1) < 10 ? "0" : "") +
            (now.getMonth()+1) +
            "." +now.getFullYear();

        var formatted =
            (now.getHours() < 10 ? "0" : "") +
            now.getHours() +
            ":" +
            (now.getMinutes() < 10 ? "0" : "") +
            now.getMinutes() +
            ":" +
            (now.getSeconds() < 10 ? "0" : "") +
            now.getSeconds();
        $(".timecont").html(formatted);
        $(".datecont").html(formDate);

        setTimeout(function () {
            getTime();
        }, 1000);
    }
    getTime();

    function removeTags(str) {
        if ((str === null) || (str === ''))
            return false;
        else
            str = str.toString();
     
        // Regular expression to identify HTML tags in
        // the input string. Replacing the identified
        // HTML tag with a null string.
        return str.replace(/(<([^>]+)>)/ig, '');
    }

    function nl2br (str, replaceMode, isXhtml) {

        var breakTag = (isXhtml) ? '<br />' : '<br>';
        var replaceStr = (replaceMode) ? '$1'+ breakTag : '$1'+ breakTag +'$2';
        return (str + '').replace(/([^>\r\n]?)(\r\n|\n\r|\r|\n)/g, replaceStr);
    }

    timeoutId = {};
    let imageFunction = [];
    let oldId = -1;

    var READING_WPM = 200; // average adult reading speed (words per minute)
    var MIN_SLIDE_DURATION = 8000;
    var TEXT_TAIL_BUFFER = 2500;
    var textScrollFrame = null;

    function stopTextScroll() {
        if (textScrollFrame) {
            cancelAnimationFrame(textScrollFrame);
            textScrollFrame = null;
        }
    }

    /**
     * Scroll overflowing slide text slowly upwards after an initial reading
     * delay. Timing is derived from READING_WPM and rendered line dimensions.
     * Returns the total slide duration in milliseconds.
     */
    function startTextScroll() {
        stopTextScroll();

        var el = $('body').find('.mySlidesText').get(0);
        if (!el) {
            return MIN_SLIDE_DURATION;
        }

        el.scrollTop = 0;

        var text = (el.textContent || '').replace(/\s+/g, ' ').trim();
        var words = text ? text.split(' ').length : 0;
        var readingSeconds = Math.max(words * (60 / READING_WPM), 1.5);
        var readingMs = readingSeconds * 1000;
        var clientHeight = el.clientHeight;
        var scrollHeight = el.scrollHeight;
        var maxScroll = Math.max(0, scrollHeight - clientHeight);

        if (maxScroll < 4) {
            return Math.max(MIN_SLIDE_DURATION, readingMs + TEXT_TAIL_BUFFER);
        }

        var computed = window.getComputedStyle(el);
        var fontSize = parseFloat(computed.fontSize) || 16;
        var lineHeight = parseFloat(computed.lineHeight);
        if (!lineHeight || isNaN(lineHeight)) {
            lineHeight = fontSize * 1.5;
        }

        var width = el.clientWidth || 400;
        var charsPerLine = Math.max(18, width / (fontSize * 0.52));
        var wordsPerLine = Math.max(3, charsPerLine / 6.2);
        var secondsPerLine = (wordsPerLine / READING_WPM) * 60;
        var pxPerSecond = lineHeight / Math.max(secondsPerLine, 0.8);
        pxPerSecond = Math.min(Math.max(pxPerSecond, 4), 30);

        var scrollDuration = (maxScroll / pxPerSecond) * 1000;
        var visibleFraction = Math.min(1, clientHeight / Math.max(scrollHeight, 1));
        var initialDelay = Math.min(Math.max(readingMs * visibleFraction + 1000, 2500), 15000);

        var startTime = null;

        function step(timestamp) {
            if (!el.isConnected) {
                textScrollFrame = null;
                return;
            }

            if (startTime === null) {
                startTime = timestamp;
            }

            var elapsed = timestamp - startTime;

            if (elapsed >= initialDelay) {
                var scrollElapsed = Math.min(elapsed - initialDelay, scrollDuration);
                el.scrollTop = Math.min(maxScroll, (scrollElapsed / 1000) * pxPerSecond);

                if (scrollElapsed >= scrollDuration) {
                    textScrollFrame = null;
                    return;
                }
            }

            textScrollFrame = requestAnimationFrame(step);
        }

        textScrollFrame = requestAnimationFrame(step);

        return initialDelay + scrollDuration + TEXT_TAIL_BUFFER;
    }

    function startSlideShow(slideId) {
        let crrSlideId = 0;
        let slideImageTime = 2000;
        let crrSlideImage = 0;
        let crrSlideImageId = 0;
        let slideImages = [];
        
        
        $.ajaxSetup({
            headers: {
                'X-CSRF-TOKEN': window.csrf_token
            }
        });
        let req = $.ajax({
            url: window.getCurrentSlide,
            method: 'POST',
            data: {slideId: slideArr[slideId]},
            crossDomain: true,
            async: true,
            dataType: 'json',
            success: function(result){ 
                //console.log(result);
                let slideTitle = result[0].slide_title;
                let slideContent = nl2br(result[0].slide_content);
                let permalink = result[0].permalink;
                $('body').find('.qrcode').html('');
                if(permalink != null) {                
                    new QRCode("qrcode", {
                        text: permalink,
                        width: 150,
                        height: 150,
                        colorDark: "#000000",
                        colorLight: "#ffffff",
                        correctLevel: QRCode.CorrectLevel.H,
                    });
                }
                $('body').find('.slideTitle').html(slideTitle);
                $('body').find('.slideContent').html(slideContent);
                slideImages = result[0].slide_images;
                let slideImagesCnt = slideImages.length;

                if(slideImagesCnt > 0) {
                    newId = slideId;
                    if(oldId != newId) {
                            clearTimeout(timeoutId[oldId]);
                            currImage = 0;
                            startSlideImages(slideImages, slideImagesCnt, newId, true);
                            oldId = newId;
                    }
                } else {
                    clearTimeout(timeoutId[oldId]);
                    oldId = slideId;
                    $('.slide-images').html('<img src="'+imgPath+'/logo_b.png" style="position:absolute;width:100%;height:100%;object-fit:contain;">');
                }

                var slideDuration = startTextScroll();

                setTimeout(function () {
                    slideId++;
                    let crrSlideId = slideId+1;

                    if(slideArrCnt < crrSlideId) {
                        slideId = 0;
                    }
                    startSlideShow(slideId);
                }, slideDuration);
            }
        });
    }

    let currImage = 0;

    function startSlideImages(slideImages, slideImagesCnt, slideId, start) {
        //console.log('startSlideImages');
        //console.log('currImage: '+currImage);
        //console.log('slideImagesCnt: '+slideImagesCnt);
        
        if(start) {
            currImage = 0;
            $('.slide-images').html('<img id="'+currImage+'" src="'+imgPath+'/uploads/'+slideImages[currImage].tv_img+'" style="position:absolute;width:100%;height:100%;object-fit:contain;display:none;">');
            $('body').find('img#'+currImage).fadeIn();
            start = false;
            currImage++;
        } else {
            start = false;
            oldImage = currImage-1;
            //console.log('oldImage: '+oldImage+' currImage: '+currImage);
            $.when($('body').find('img#'+oldImage).fadeOut()).then(function () {
                $('.slide-images').html('<img id="'+currImage+'" src="'+imgPath+'/uploads/'+slideImages[currImage].tv_img+'" style="position:absolute;width:100%;height:100%;object-fit:contain;display:none;">');
                $('body').find('img#'+currImage).fadeIn();
                currImage++;
            });
        }
        
        if(slideImagesCnt > 1) {
            //console.log('slideImagesCnt: '+slideImagesCnt+' currImage: '+currImage);
            if(slideImagesCnt == currImage) {
                currImage = 0;
            }
            timeoutId[slideId] = setTimeout(() => {
                startSlideImages(slideImages, slideImagesCnt, slideId, false);
            }, 7000);
        }

    }
});
