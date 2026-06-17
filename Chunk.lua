local Block = require("Block")

local Chunk = {}
Chunk.__index = Chunk

-- Определение граней в правильном порядке обхода:
-- v1: Левый-Нижний угол, v2: Правый-Нижний угол, v3: Правый-Верхний угол, v4: Левый-Верхний угол.
local faces_def = {
    { -- Front  (-Z)
        verts = {{0,0,0}, {1,0,0}, {1,1,0}, {0,1,0}},
        type = "side",
        neighbor = {0, 0, -1}
    },
    { -- Back   (+Z)
        verts = {{1,0,1}, {0,0,1}, {0,1,1}, {1,1,1}},
        type = "side",
        neighbor = {0, 0, 1}
    },
    { -- Top    (+Y)
        verts = {{0,1,0}, {1,1,0}, {1,1,1}, {0,1,1}},
        type = "top",
        neighbor = {0, 1, 0}
    },
    { -- Bottom (-Y)
        verts = {{0,0,1}, {1,0,1}, {1,0,0}, {0,0,0}},
        type = "bottom",
        neighbor = {0, -1, 0}
    },
    { -- Right  (+X)
        verts = {{1,0,0}, {1,0,1}, {1,1,1}, {1,1,0}},
        type = "side",
        neighbor = {1, 0, 0}
    },
    { -- Left   (-X)
        verts = {{0,0,1}, {0,0,0}, {0,1,0}, {0,1,1}},
        type = "side",
        neighbor = {-1, 0, 0}
    },
}

function Chunk.new(cx, cz, world)
    local self = setmetatable({}, Chunk)
    self.cx, self.cz = cx, cz
    self.world = world
    self.size_x = 16
    self.size_y = 32
    self.size_z = 16
    self.data = {}
    self.mesh = nil
    self.dirty = true
    
    for x = 1, self.size_x do
        self.data[x] = {}
        for y = 1, self.size_y do
            self.data[x][y] = {}
            for z = 1, self.size_z do
                self.data[x][y][z] = 0
            end
        end
    end
    
    return self
end

function Chunk:generate()
    local mat = require("MathUtils")
    for x = 1, self.size_x do
        local worldX = (self.cx - 1) * self.size_x + x
        for z = 1, self.size_z do
            local worldZ = (self.cz - 1) * self.size_z + z
            
            -- Генерация красивого холмистого ландшафта
            local n = mat.fbm2D(worldX, worldZ, 4)
            local h = math.floor(n * 16) + 4 -- Высота от 4 до 20 блоков
            
            for y = 1, self.size_y do
                if y > h then
                    self.data[x][y][z] = 0 -- Воздух
                elseif y == h then
                    self.data[x][y][z] = 1 -- Трава
                elseif y > h - 3 then
                    self.data[x][y][z] = 2 -- Земля
                else
                    self.data[x][y][z] = 3 -- Камень
                end
            end
        end
    end
    self.dirty = true
end

function Chunk:buildMesh()
    if not self.dirty then return self.mesh end
    
    local vertices = {}
    local vertexFormat = {
        {"VertexPosition", "float", 3},
        {"VertexTexCoord", "float", 2},
        {"VertexColor", "byte", 4}, -- Содержит классическое плоское направленное освещение
    }
    
    for x = 1, self.size_x do
        local wx = (self.cx - 1) * self.size_x + x
        for y = 1, self.size_y do
            for z = 1, self.size_z do
                local id = self.data[x][y][z]
                
                if id and id ~= 0 then
                    local wz = (self.cz - 1) * self.size_z + z
                    
                    for _, face in ipairs(faces_def) do
                        -- Кросс-чанковое отсечение невидимых граней (Face Culling)
                        local nx = wx + face.neighbor[1]
                        local ny = y + face.neighbor[2]
                        local nz = wz + face.neighbor[3]
                        
                        local neighbor_id = self.world:getBlock(nx, ny, nz)
                        local is_transparent = Block.isTransparent(neighbor_id)
                        
                        -- Рисуем только если соседний блок прозрачный (воздух, стекло, листья и т.д.)
                        if is_transparent then
                            local u, v = Block.getUV(id, face.type)
                            local v1, v2, v3, v4 = face.verts[1], face.verts[2], face.verts[3], face.verts[4]
                            local ox, oy, oz = wx - 1, y - 1, wz - 1
                            
                            -- Устранение швов между блоками (Pixel Bleeding/Seams Correction)
                            local eps = 0.005 * Block.UV_SIZE
                            local u1, v1_uv = u + eps, v + eps
                            local u2, v2_uv = u + Block.UV_SIZE - eps, v + Block.UV_SIZE - eps
                            
                            -- КЛАССИЧЕСКОЕ ПЛОСКОЕ НАПРАВЛЕННОЕ ОСВЕЩЕНИЕ ИЗ СТАРЫХ ВЕРСИЙ МАЙНКРАФТА (Alpha/Beta)
                            -- Каждая грань блока имеет одну сплошную, плоскую заливку своей яркости:
                            local shade = 1.0
                            if face.type == "top" then
                                shade = 1.0       -- Верх: 100% яркости (прямой солнечный свет)
                            elseif face.type == "side" then
                                if face.neighbor[1] ~= 0 then
                                    shade = 0.80  -- Восток/Запад (ось X): 80% яркости
                                else
                                    shade = 0.60  -- Север/Юг (ось Z): 60% яркости
                                end
                            elseif face.type == "bottom" then
                                shade = 0.50      -- Низ: 50% яркости (самая темная грань)
                            end
                            
                            local r = math.floor(255 * shade)
                            local g = math.floor(255 * shade)
                            local b = math.floor(255 * shade)
                            local a = 255
                            
                            -- Треугольник 1 (все вершины грани имеют строго одинаковый цвет r, g, b, a для плоской заливки!)
                            table.insert(vertices, {ox+v1[1], oy+v1[2], oz+v1[3], u1, v2_uv, r, g, b, a})
                            table.insert(vertices, {ox+v2[1], oy+v2[2], oz+v2[3], u2, v2_uv, r, g, b, a})
                            table.insert(vertices, {ox+v3[1], oy+v3[2], oz+v3[3], u2, v1_uv, r, g, b, a})
                            
                            -- Треугольник 2
                            table.insert(vertices, {ox+v1[1], oy+v1[2], oz+v1[3], u1, v2_uv, r, g, b, a})
                            table.insert(vertices, {ox+v3[1], oy+v3[2], oz+v3[3], u2, v1_uv, r, g, b, a})
                            table.insert(vertices, {ox+v4[1], oy+v4[2], oz+v4[3], u1, v1_uv, r, g, b, a})
                        end
                    end
                end
            end
        end
    end
    
    if #vertices > 0 then
        self.mesh = love.graphics.newMesh(vertexFormat, vertices, "triangles", "static")
    else
        self.mesh = nil
    end
    
    self.dirty = false
    return self.mesh
end

return Chunk
