-- @docclass
UIStatsBar = extends(UIWidget, 'UIStatsBar')

function UIStatsBar.create()
    local stats = UIStatsBar.internalCreate()
    stats.bar = stats:getChildById('bar')
    stats.text = stats:getChildById('text')
    stats.onGeometryChange = function()
        stats:setValue(stats.currentValue, stats.currentTotal)
        stats:reloadBorder()
    end
    return stats
end

function UIStatsBar:reloadBorder()
    if not self.grade then
        if self.statsOrientation == 'horizontal' then
            self.grade = self:getChildById('horizontalGrade')
        elseif self.statsOrientation == 'vertical' then
            self.grade = self:getChildById('verticalGrade')
        end
    end

    for _, child in ipairs(self.grade:getChildren()) do
        if string.len(tostring(child:getId())) >= 6 and string.sub(tostring(child:getId()), 1, 6) == "grade_" then
            child:hide()
        end
    end

    if not self.statsGradeColor then
        self.grade:hide()
        return
    end

    self.grade:show()

    -- Borders
    for _, child in ipairs(self.grade:getChildren()) do
        if string.len(child:getId()) >= 13 and string.sub(child:getId(), 1, 13) == 'grade_border_' then
            child:show()
            child:setBackgroundColor(self.statsGradeColor)
        end
    end

    -- Markers
    local markerOffset = 3
    for _, child in ipairs(self.grade:getChildren()) do
        if self.statsGrade == 3 then
            if child:getId() == 'grade_left_1' then
                child:show()
                if self.statsOrientation == 'horizontal' then
                    child:setMarginLeft(((self:getWidth() - 2) * 0.33) - markerOffset)
                else
                    child:setMarginTop(((self:getHeight() - 2) * 0.33) - markerOffset)
                end
            elseif child:getId() == 'grade_right_1' then
                child:show()
                if self.statsOrientation == 'horizontal' then
                    child:setMarginRight(((self:getWidth() - 2) * 0.33) - markerOffset)
                else
                    child:setMarginBottom(((self:getHeight() - 2) * 0.33) - markerOffset)
                end
            end
        elseif self.statsGrade == 4 then
            if child:getId() == 'grade_left_1' then
                child:show()
                if self.statsOrientation == 'horizontal' then
                    child:setMarginLeft(((self:getWidth() - 2) * 0.25) - markerOffset)
                else
                    child:setMarginTop(((self:getHeight() - 2) * 0.25) - markerOffset)
                end
            elseif child:getId() == 'grade_left_2' then
                child:show()
                if self.statsOrientation == 'horizontal' then
                    child:setMarginLeft(((self:getWidth() - 2) * 0.5) - markerOffset)
                else
                    child:setMarginTop(((self:getHeight() - 2) * 0.5) - markerOffset)
                end
            elseif child:getId() == 'grade_right_1' then
                child:show()
                if self.statsOrientation == 'horizontal' then
                    child:setMarginRight(((self:getWidth() - 2) * 0.25) - markerOffset)
                else
                    child:setMarginBottom(((self:getHeight() - 2) * 0.25) - markerOffset)
                end
            end
        end
    end
end

function UIStatsBar:onStyleApply(styleName, styleNode)
    for name, value in pairs(styleNode) do
        if name == 'statsbar-type' then
            self.statsType = value
        elseif name == 'statsbar-size' then
            self.statsSize = value
        elseif name == 'statsbar-text' then
            self.showText = value
        elseif name == 'statsbar-orientation' then
            self.statsOrientation = value
        elseif name == 'statsbar-grade' then
            self.statsGrade = value
        elseif name == 'statsbar-gradecolor' then
            self.statsGradeColor = value
        elseif name == 'statsbar-inset' then
            -- How far the bar sits inside the widget on each side. 1 for the
            -- usual 1px frame; TSR's see-through top bars (StatsBarUpClear) use
            -- 2 for their 2px black outline, so a full bar ends inside it.
            self.statsInset = tonumber(value)
        end
    end
end

function UIStatsBar:setValue(value, total)
    if not (value) or not (total) or total == 0 or not (self.statsType) or not (self.statsSize) or not (self.statsOrientation) then
        return
    end

    value = math.min(total, math.max(0, value))
    self.currentValue = value
    self.currentTotal = total

    -- Bar dimension
    local inset = self.statsInset or 1
    if self.statsOrientation == 'horizontal' then
        self.bar:setWidth(((self:getWidth() - 2 * inset) * value) / total)
    elseif self.statsOrientation == 'vertical' then
        self.bar:setHeight(((self:getHeight() - 2 * inset) * value) / total)
    else
        return
    end

    -- Bar color. The bands are the health arc's (game_healthcircle) and the
    -- creature bar's, so all three change colour at the same health. The image
    -- names are not the bands: _95 is light green, _60 yellow, _30 red.
    local percent = (value * 100) / total
    if self.statsType == 'health' then
        if percent > 92 then
            self.bar:setImageSource('/images/bars/' ..
                self.statsOrientation .. '_health_progressbar_' .. self.statsSize .. '_100')
        elseif percent > 60 then
            self.bar:setImageSource('/images/bars/' ..
                self.statsOrientation .. '_health_progressbar_' .. self.statsSize .. '_95')
        elseif percent > 30 then
            self.bar:setImageSource('/images/bars/' ..
                self.statsOrientation .. '_health_progressbar_' .. self.statsSize .. '_60')
        elseif percent > 8 then
            self.bar:setImageSource('/images/bars/' ..
                self.statsOrientation .. '_health_progressbar_' .. self.statsSize .. '_30')
        elseif percent > 3 then
            self.bar:setImageSource('/images/bars/' ..
                self.statsOrientation .. '_health_progressbar_' .. self.statsSize .. '_10')
        else
            self.bar:setImageSource('/images/bars/' ..
                self.statsOrientation .. '_health_progressbar_' .. self.statsSize .. '_4')
        end
    elseif self.statsType == 'mana' then
        self.bar:setImageSource('/images/bars/' .. self.statsOrientation .. '_mana_progressbar_' .. self.statsSize)
    elseif self.statsType == 'manashield' then
        self.bar:setImageSource('/images/bars/' .. self.statsOrientation .. '_manashield_progressbar_' .. self.statsSize)
    elseif self.statsType == 'experience' then
        self.bar:setImageSource('/images/bars/' .. self.statsOrientation .. '_experience_progressbar_' .. self.statsSize)
    elseif self.statsType == 'skill' then
        self.bar:setImageSource('/images/bars/' .. self.statsOrientation .. '_skill_progressbar_' .. self.statsSize)
    end

    -- Text
    if self.showText then
        self.text:show()
        if self.manaShieldText then
            self.text:setText(self.manaShieldText)
        else
            self.text:setText(value .. '/' .. total)
        end
    else
        self.text:hide()
    end
end
